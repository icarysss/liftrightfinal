// ============================================================
//  LiftRight Firmware – MASTER unit (ESP32-C3)
//  EMG + MPU6050 (anchor) + MPU6050 (mover) + Madgwick, local sensing
//  + ESP-NOW receiver (gets SLAVE unit's packet)
//  + BLE GATT notifier (streams MASTER+SLAVE combined packet)
// ============================================================
//
//  ROLE OF THIS UNIT:
//   - Samples its own EMG + 2x MPU6050 exactly like the original
//     single-unit firmware.
//   - Listens on ESP-NOW for packets sent by the SLAVE unit.
//   - Every BLE_NOTIFY_MS, packs {masterPacket, slavePacket, seq}
//     into one buffer and sends it as a BLE notification.
//
//  SETUP STEPS:
//   1. Flash this sketch first. Open Serial Monitor @115200 -
//      it prints "MASTER MAC: XX:XX:XX:XX:XX:XX" on boot.
//   2. Paste that MAC into LiftRight_Slave.ino's MASTER_MAC[].
//   3. Flash the slave sketch onto the second board.
//   4. Both boards must use the same Wi-Fi channel for ESP-NOW -
//      WIFI_CHANNEL below must match on both sketches.
//   5. Connect to the BLE device named "LiftRight" from your
//      phone/PC app (or nRF Connect to sanity-check) and enable
//      notifications on TELEMETRY_CHAR_UUID.
// ============================================================

#include <Arduino.h>
#include <Wire.h>
#include <WiFi.h>
#include <esp_now.h>
#include <esp_wifi.h>

#include <BLEDevice.h>
#include <BLEServer.h>
#include <BLEUtils.h>
#include <BLE2902.h>

// -- ESP-NOW config -------------------------------------------
#define WIFI_CHANNEL  1   // must match slave

// -- BLE config -------------------------------------------------
#define DEVICE_NAME           "LiftRight"
#define SERVICE_UUID          "8f3b8f00-0a1b-4e9a-9c2e-7a9f3a0c1001"
#define TELEMETRY_CHAR_UUID   "8f3b8f00-0a1b-4e9a-9c2e-7a9f3a0c1002"
#define CONTROL_CHAR_UUID     "8f3b8f00-0a1b-4e9a-9c2e-7a9f3a0c1003"
#define BLE_NOTIFY_MS         10     // 100 Hz notify rate

// >>> FILL THIS IN with the MAC address printed by the slave <<<
static uint8_t SLAVE_MAC[6] = { 0x10, 0x00, 0x3b, 0xaf, 0xb5, 0xd8 };

// -- Control characteristic command byte format (from Flutter app) -------
//   target : 0 = motor:master, 1 = motor:slave, 2 = motor:both,
//             3 = calibrate:master, 4 = calibrate:slave, 5 = calibrate:both
//   state  : motor targets: 1 = vibrate ON, 0 = OFF. calibrate targets: unused.
#define CMD_TARGET_MASTER             0
#define CMD_TARGET_SLAVE              1
#define CMD_TARGET_BOTH               2
#define CMD_TARGET_CALIBRATE_MASTER   3
#define CMD_TARGET_CALIBRATE_SLAVE    4
#define CMD_TARGET_CALIBRATE_BOTH     5

// Sent master -> slave over ESP-NOW - distinct from the app's control-
// characteristic byte format above, since this hop has its own wire layout.
#define CMD_TYPE_MOTOR      0
#define CMD_TYPE_CALIBRATE  1

typedef struct __attribute__((packed)) {
  uint8_t cmdType;   // CMD_TYPE_MOTOR or CMD_TYPE_CALIBRATE
  uint8_t value;     // motor: 0/1 on/off. calibrate: unused, send 0.
} CommandPacket;

// -- Pins (same as original) -----------------------------------
#define EMG_PIN     1
#define SAMPLE_US   1000       // 1 kHz EMG
#define I2C_SDA     6
#define I2C_SCL     7
#define MOTOR_PIN   0          // optional vibration motor, master only

// -- MPU6050 (anchor: tricep / shin) -----------------------------
#define MPU1_ADDR        0x68
#define MPU_PWR_MGMT_1   0x6B
#define MPU_ACCEL_XOUT_H 0x3B
#define IMU_SAMPLE_MS    10    // 100 Hz

// -- MPU6050 #2 (mover: forearm / hamstring) ---------------------
// Second MPU6050 shares the I2C bus with the anchor, so it MUST use the
// alternate address 0x69 (its AD0 pin tied HIGH). 0x68 is already taken by
// MPU1. Register map, scale factors and driver (mpuInit/mpuRead) are shared
// with the anchor above - both sensors are now identical MPU6050s.
#define MPU2_ADDR        0x69

#define FLEX_THRESHOLD  200.0f

#define MADGWICK_BETA   0.1f    // kept only as an A/B fallback - loop() now calls mahonyUpdate(), see below
#define DEG2RAD         0.0174533f

// -- Drift-correction config ------------------------------------
#define GYRO_CAL_SAMPLES 2000     // ~2 s of samples averaged at boot
#define GYRO_DEADBAND    0.4f     // deg/s: ignore rotation below this at rest

// Boot-time calibration only sees a couple of seconds at one temperature -
// MEMS gyro zero-rate offset drifts as the chip warms up during normal use,
// and yaw has no accelerometer reference to correct it, so any leftover
// bias there integrates forever in one direction. mahonyUpdate() below
// re-estimates bias continuously via integral feedback instead of trusting
// the boot value for the whole session - Kp is the usual proportional/
// accel-correction gain (plays the role MADGWICK_BETA played), Ki governs
// how fast the bias integral converges. Split per-IMU since two
// MPU6050s can still differ unit-to-unit in bias-stability. First-pass
// values, not derived - see the firmware plan's tuning procedure.
#define MAHONY_KP    0.5f
#define MAHONY_KI_1  0.02f   // IMU1 = MPU6050 (anchor)
#define MAHONY_KI_2  0.02f   // IMU2 = MPU6050 (mover)

// -- ZUPT/ZARU (Zero-Velocity / Zero-Angular-Rate Update) ------------------
// Detects genuine stillness per-IMU from gyro magnitude, gated by accelTrust()
// (so a free-fall moment or a mid-rep directional-reversal dip isn't
// mistaken for rest), then directly recomputes mahonyBias from the raw gyro
// average over that window. This is the only mechanism that can correct the
// YAW component of bias - accelerometer-based correction (the Mahony integral
// above) structurally cannot, since gravity direction doesn't change with yaw
// rotation, so the Mahony error vector's yaw component is always ~0 regardless
// of true yaw bias. Modeled on emg_rep_detector.dart's dwell-time/refractory
// pattern (minActiveMs/minRestMs/refractoryMs), translated to gyro-magnitude-
// below-threshold instead of EMG-envelope-above-threshold. First-pass values,
// not derived - same caveat as MAHONY_KP/KI above.
#define ZUPT_GYRO_THRESH_DPS   3.0f   // deg/s magnitude below this = "still" candidate
#define ZUPT_ACCEL_TRUST_MIN   0.6f   // accelTrust() now scale-correct (peaks ~1.0 at rest); 0.6 leaves margin for accel noise
#define ZUPT_DWELL_MS          400    // raised from 200: a slow mid-rep turnaround can hold ~200ms and falsely fire; genuine between-rep rest lasts longer
#define ZUPT_REFRACTORY_MS     500    // cooldown after a correction before re-arming
// Adaptive EMG rest gate (replaces a fixed threshold that only fit the arm). A
// running floor tracks each muscle's relaxed level; 'rest' = envelope near it.
// Quads/hams/glutes rest at a higher raw envelope than biceps, so a per-muscle
// self-calibrating floor is what lets ZUPT work across all four exercises.
#define EMG_REST_MULT          1.8f    // rest if envelope < floor*MULT + ADD
#define EMG_REST_ADD           60.0f   // additive margin so a ~0 floor still opens the gate
#define EMG_FLOOR_DOWN         0.05f   // floor eases DOWN toward a lower envelope this fast
#define EMG_FLOOR_UP           0.0005f // and creeps UP slowly, so contractions don't inflate it
#define ZUPT_BLEND             0.4f   // soft-update fraction: a spurious fire only nudges bias 40% toward the sample instead of overwriting it

// ================================================================
//  WIRE PACKET FORMAT – must match the Slave sketch exactly
// ================================================================
typedef struct __attribute__((packed)) {
  uint8_t  unitId;          // 0 = master, 1 = slave
  uint32_t timestamp_ms;
  int32_t  emgRaw;
  int32_t  emgNotched;
  int32_t  emgEnvelope;
  uint8_t  flexing;
  float    imu1_roll, imu1_pitch, imu1_yaw;
  float    imu1_q0, imu1_q1, imu1_q2, imu1_q3;
  float    imu2_roll, imu2_pitch, imu2_yaw;
  float    imu2_q0, imu2_q1, imu2_q2, imu2_q3;
  float    jointAngle;
  // Raw IMU samples - appended so every existing field keeps its byte offset.
  // Accel in g, gyro in deg/s, in each sensor's OWN body frame. imu1 = anchor,
  // imu2 = mover. These let joint angle be recomputed offline from raw, instead
  // of trusting the on-device scalar. 12 floats = 48 bytes added per packet.
  float    imu1_ax, imu1_ay, imu1_az;
  float    imu1_gx, imu1_gy, imu1_gz;
  float    imu2_ax, imu2_ay, imu2_az;
  float    imu2_gx, imu2_gy, imu2_gz;
} SensorPacket;

typedef struct __attribute__((packed)) {
  uint32_t      seq;
  SensorPacket  master;
  SensorPacket  slave;
} CombinedPacket;

static SensorPacket   localPacket;     // this unit's latest data
static SensorPacket   remotePacket;    // latest data received from slave
static volatile bool  remoteFresh   = false;
static uint32_t       notifySeq     = 0;

// ================================================================
//  EMG FILTER COEFFICIENTS (identical to original)
// ================================================================
static float hp_x1 = 0.0f, hp_y1 = 0.0f;
#define HP_ALPHA 0.9875f

static float lp_y1 = 0.0f;
#define LP_ALPHA 0.7586f

static float nx1 = 0.0f, nx2 = 0.0f, ny1 = 0.0f, ny2 = 0.0f;
#define N_B0  0.95654f
#define N_B1 -1.61803f
#define N_B2  0.95654f
#define N_A1 -1.61803f
#define N_A2  0.91309f

static float env_y1 = 0.0f;
#define ENV_ALPHA 0.97f

// ================================================================
//  IMU STATE
// ================================================================
struct Quaternion { float q0 = 1.0f, q1 = 0.0f, q2 = 0.0f, q3 = 0.0f; };
struct ImuReading  { float ax = 0, ay = 0, az = 0, gx = 0, gy = 0, gz = 0; };

static Quaternion  qIMU1, qIMU2;
static ImuReading  imu1, imu2;
// Per-IMU gyro bias (deg/s) from the boot calibration average - used only
// to seed mahonyBias1/2 below, not touched again afterward.
struct GyroBias { float x = 0, y = 0, z = 0; };
static GyroBias    bias1, bias2;

// Continuously-estimated gyro bias (deg/s), the Mahony filter's integral
// feedback term - replaces the old adaptBiasIfStationary() heuristic with a
// principled, ungated correction: error only arises from accel disagreement
// (already trust-weighted against linear-acceleration contamination during
// real motion), so it self-gates instead of needing an explicit "is this
// stationary" check.
struct MahonyBias { float x = 0, y = 0, z = 0; };
static MahonyBias  mahonyBias1, mahonyBias2;

// Per-IMU ZUPT stillness-detector state - see zuptStep() below. Tracks a
// candidate still-window (gyro magnitude below threshold, accel trust high)
// and accumulates raw gyro samples to average once the dwell time is met.
struct ZuptState {
  bool          stillCandidate    = false;
  unsigned long candidateStartMs  = 0;
  unsigned long refractoryUntilMs = 0;
  double        sumGx = 0, sumGy = 0, sumGz = 0;
  int           sampleCount = 0;
};
static ZuptState   zupt1, zupt2;
static float roll1, pitch1, yaw1, roll2, pitch2, yaw2, jointAngle;
static unsigned long lastImuMicros = 0;
static unsigned long systemStartTime = 0;

// -- Complementary-filter tilt state (gravity-referenced, drift-free) -------
// This replaces the Mahony/ZUPT/relative-quaternion/hinge-axis stack. Each
// IMU's pitch & roll are anchored to gravity by the accelerometer every
// sample (so they cannot drift), with the gyro only smoothing fast motion.
// The flexion angle is then the DIFFERENCE of the two segments' pitch - also
// drift-free, since both pitches share the same gravity reference. Yaw (the
// only thing consumer IMUs can't hold without a magnetometer) is never used.
struct Tilt { float roll = 0.0f, pitch = 0.0f, accBase = 1.0f; bool inited = false; };
static Tilt tilt1, tilt2;
// Latest accel magnitudes, exposed for the diagnostic print so we can SEE
// whether each sensor is reading ~1 g at rest (a stuck value means its
// correction was being gated off).
static float accNorm1 = 0.0f, accNorm2 = 0.0f;
// Self-calibrating per-IMU 1g magnitude, seeded from the boot still-window and
// tracked slowly at rest. accelTrust()/ZUPT reference THIS instead of 1.0f.
static float gravBase1 = 1.0f, gravBase2 = 1.0f;
// ZUPT commit counters - printed in the diagnostic line so you can SEE the yaw
// bias getting re-zeroed each time the limb rests (should tick up when still).
static uint32_t zuptFires1 = 0, zuptFires2 = 0;
// Drift-free accel-only joint proxy: the angle between the two segments' gravity
// vectors, low-pass filtered. Never integrates -> CANNOT drift. See accelAngleBetween().
static float accelFlexDeg = 0.0f;
// CSV data-logging toggle (serial 'l'): streams raw IMU + both angle channels +
// EMG + rest flag for offline AI feature extraction.
static bool csvLogging = false;
// Adaptive EMG relaxed-floor and the rest threshold derived from it each sample.
static float emgRestFloor     = 0.0f;
static float emgRestThreshold = 150.0f;
static bool  emgFloorInit     = false;   // re-seeded on (re)calibration for a new muscle
// Off-axis (frontal-plane) deviation of the joint = the SWING component the hinge
// model normally discards. For a knee this grows with valgus/varus or tibial
// rotation, so it's exposed as its own AI channel instead of being thrown away.
static float offAxisDeg = 0.0f;
// Flexion zero-offset captured at the "hold straight" pose by the calibrate
// command, so 0 deg means "straight". Drift-free and instant - no motion
// protocol, no hinge-axis estimation.
static float jointAngleOffset = 0.0f;
static float rawJointAngle    = 0.0f;   // latest (pitch2 - pitch1) before offset

// -- Hinge-axis calibration state ----------------------------------
// The joint's true bend axis as calibrated by startHingeCalibration(), in
// the relative (IMU1<-IMU2) frame - see the swing/twist decomposition this
// feeds below. Stays at this default until the app's calibration screen
// triggers a real calibration over BLE.
struct Vec3 { float x = 0, y = 0, z = 0; };
static Vec3 hingeAxis = {0, 1, 0};

// The qRel captured at the "hold straight" pose when calibration last
// succeeded - swingAngleDeg is computed relative to THIS, not raw qRel, so
// 0 deg means "however you were holding the joint when you calibrated."
// Without this, the reported angle floats at whatever offset the two
// sensors' physical mounting happens to produce at full extension, since
// qRel itself has no reason to be near identity there.
static Quaternion straightQRel = {1, 0, 0, 0};

// Non-blocking calibration-in-progress state, advanced from inside the
// normal IMU loop tick (see loop() below) rather than blocking with delay()
// the way the original boot-time version did - this can now be triggered
// on-demand from the app while BLE is connected and streaming, and a
// blocking 5s loop there would stall telemetry notifications.
static bool calibrationActive = false;
static unsigned long calibrationStartMs = 0;
static Quaternion calQRelStart;
static Quaternion calBestB;
static float calBestSeparation = 0.0f;

// App-triggered calibration now runs in TWO non-blocking phases (was: a single
// instantaneous straight-snapshot the moment the command arrived, which baked in
// whatever gyro/yaw drift existed at that millisecond - fine right after a power
// cycle when both IMUs are freshly seeded, but "messy after idle"):
//   CAL_SETTLE : hold STRAIGHT and STILL. We wait for confirmed stillness on
//                BOTH IMUs, then lock the straight-zero (straightQRel) averaged
//                over the still dwell. Only after that does the bend window start.
//   CAL_BEND   : the ~5 s window that derives the true hinge axis from motion.
enum CalPhase { CAL_NONE, CAL_SETTLE, CAL_BEND };
static CalPhase calPhase = CAL_NONE;

#define CAL_SETTLE_DWELL_MS    500    // continuous stillness required to lock straight
#define CAL_SETTLE_TIMEOUT_MS  6000   // give up waiting for stillness, capture best-effort
#define CAL_SETTLE_GYRO_DPS    3.0f   // per-IMU |gyro| below this = still candidate
static unsigned long calSettleStartMs = 0;   // when CAL_SETTLE began
static unsigned long calStillStartMs  = 0;   // start of current still streak (0 = not still)
static Quaternion    calStraightAccum = {0, 0, 0, 0};  // summed qRel over the still streak
static uint32_t      calStraightCount = 0;

// -- BLE objects ---------------------------------------------------
BLEServer*         pServer       = nullptr;
BLECharacteristic*  pTelemetryChar = nullptr;
BLECharacteristic*  pControlChar   = nullptr;
static volatile bool bleConnected = false;

// ================================================================
//  EMG FILTERS
// ================================================================
float highpass(float x) { float y = HP_ALPHA*(hp_y1+x-hp_x1); hp_x1=x; hp_y1=y; return y; }
float lowpass(float x)  { float y = LP_ALPHA*x + (1.0f-LP_ALPHA)*lp_y1; lp_y1=y; return y; }
float notch60(float x) {
  float y = N_B0*x + N_B1*nx1 + N_B2*nx2 - N_A1*ny1 - N_A2*ny2;
  nx2=nx1; nx1=x; ny2=ny1; ny1=y; return y;
}
float envelope(float x) { float y = ENV_ALPHA*env_y1 + (1.0f-ENV_ALPHA)*fabsf(x); env_y1=y; return y; }

// ================================================================
//  MPU6050
// ================================================================
void mpuInit(uint8_t addr) {
  auto wr = [&](uint8_t reg, uint8_t val) {
    Wire.beginTransmission(addr);
    Wire.write(reg);
    Wire.write(val);
    Wire.endTransmission(true);
  };
  wr(MPU_PWR_MGMT_1, 0x00);  // wake from sleep
  // DLPF was left OFF by default (256 Hz bandwidth) - raw accel/gyro were very
  // noisy, and that noise fed straight into the Mahony accel correction and the
  // ZUPT stillness detector. CONFIG=0x03 -> ~44 Hz accel / 42 Hz gyro bandwidth.
  wr(0x1A, 0x03);            // CONFIG: DLPF ~44 Hz
  // Set full-scale explicitly so the /131.0f and /16384.0f scale factors below
  // are guaranteed correct instead of relying on power-on defaults.
  wr(0x1B, 0x00);            // GYRO_CONFIG:  +/-250 dps -> 131 LSB/dps
  wr(0x1C, 0x00);            // ACCEL_CONFIG: +/-2g      -> 16384 LSB/g
}

// Returns false on any I2C transfer failure - callers must NOT use `out`
// in that case, since it's left holding whatever it had last cycle.
bool mpuRead(uint8_t addr, ImuReading &out) {
  Wire.beginTransmission(addr);
  Wire.write(MPU_ACCEL_XOUT_H);
  if (Wire.endTransmission(false) != 0) return false;   // NACK/bus error on the address phase

  uint8_t received = Wire.requestFrom(addr, (uint8_t)14, (uint8_t)true);
  if (received < 14) {
    // A partial transfer can leave leftover bytes in the Wire buffer that
    // the *next* read would misinterpret as the start of a fresh packet -
    // drain them now instead of letting that corrupt the following sample.
    while (Wire.available()) Wire.read();
    return false;
  }

  int16_t rawAx = ((int16_t)Wire.read() << 8) | Wire.read();
  int16_t rawAy = ((int16_t)Wire.read() << 8) | Wire.read();
  int16_t rawAz = ((int16_t)Wire.read() << 8) | Wire.read();
  Wire.read(); Wire.read();
  int16_t rawGx = ((int16_t)Wire.read() << 8) | Wire.read();
  int16_t rawGy = ((int16_t)Wire.read() << 8) | Wire.read();
  int16_t rawGz = ((int16_t)Wire.read() << 8) | Wire.read();

  out.ax = rawAx / 16384.0f;
  out.ay = rawAy / 16384.0f;
  out.az = rawAz / 16384.0f;
  out.gx = rawGx / 131.0f;
  out.gy = rawGy / 131.0f;
  out.gz = rawGz / 131.0f;
  return true;
}

// -- Gyro bias calibration & application -------------------------
// Average many stationary samples to find each gyro's zero-rate offset.
// Run ONLY while the unit is held completely still. Takes a read function
// so the same averaging/deadband logic works for either sensor type.
void calibrateGyro(uint8_t addr, GyroBias &b, float &gravOut, bool (*readFn)(uint8_t, ImuReading&)) {
  double sx = 0, sy = 0, sz = 0, sa = 0;
  int good = 0;
  ImuReading r;
  for (int i = 0; i < GYRO_CAL_SAMPLES; i++) {
    // Only a successful read can contribute - averaging in a stale/failed
    // read's leftover values would bias the calibration itself.
    if (readFn(addr, r)) {
      sx += r.gx; sy += r.gy; sz += r.gz;
      sa += sqrtf(r.ax*r.ax + r.ay*r.ay + r.az*r.az);   // |accel| -> seeds the 1g baseline
      good++;
    }
    delay(1);
  }
  if (good > 0) {
    b.x = sx / good; b.y = sy / good; b.z = sz / good;
    gravOut = (float)(sa / good);   // this sensor's TRUE resting 1g magnitude
  }
}

// How much to trust an accel sample as a gravity reference, 0..1: full
// trust within +/-20% of 1g, zero trust beyond +/-60% (real movement adds
// linear acceleration on top of gravity, so a sample that far off isn't
// measuring "down" anymore). Shared by madgwickUpdate (kept as an A/B
// fallback) and mahonyUpdate below - this is "how good is this gravity
// reference," independent of which fusion algorithm consumes it.
// gravBase = this IMU's self-calibrated resting 1g magnitude (see gravBase1/2).
// Deviation is now RELATIVE to that baseline instead of a hard-coded 1.0f: the
// real MPU6050s read ~0.94g and ~1.10g at rest, so the old absolute test held
// trust near 0.70 forever - below ZUPT_ACCEL_TRUST_MIN - so ZUPT never fired and
// the yaw bias it alone can re-zero drifted freely (the jointAngle ramp at rest).
inline float accelTrust(float accNorm, float gravBase) {
  const float ACCEL_TRUST_BAND = 0.20f;
  const float ACCEL_REJECT_BAND = 0.60f;
  if (accNorm <= 0.01f || gravBase <= 0.01f) return 0.0f;
  float dev = fabsf(accNorm - gravBase) / gravBase;   // relative to THIS sensor's 1g
  if (dev >= ACCEL_REJECT_BAND) return 0.0f;
  return 1.0f - constrain(dev / ACCEL_TRUST_BAND, 0.0f, 1.0f);
}

// ================================================================
//  MADGWICK AHRS
// ================================================================
void madgwickUpdate(Quaternion &q, float gx, float gy, float gz,
                     float ax, float ay, float az, float dt) {
  gx *= DEG2RAD; gy *= DEG2RAD; gz *= DEG2RAD;

  float qDot0 = 0.5f*(-q.q1*gx - q.q2*gy - q.q3*gz);
  float qDot1 = 0.5f*( q.q0*gx + q.q2*gz - q.q3*gy);
  float qDot2 = 0.5f*( q.q0*gy - q.q1*gz + q.q3*gx);
  float qDot3 = 0.5f*( q.q0*gz + q.q1*gy - q.q2*gx);

  // Madgwick's accel correction assumes the only force on the sensor is
  // gravity (|a| == 1g). Real movement adds linear acceleration on top, so
  // during a rep the accel vector stops meaning "down" - trusting it fully
  // there is what produced spikes synced to the actual exercise motion.
  // Scale the correction weight down as |a| strays from 1g, and skip it
  // entirely past a cutoff where it's unusable as a gravity reference.
  float accNorm = sqrtf(ax*ax + ay*ay + az*az);
  const float ACCEL_TRUST_BAND = 0.20f;   // full trust within +/-20% of 1g
  const float ACCEL_REJECT_BAND = 0.60f;  // zero trust beyond +/-60% of 1g
  float accDeviation = fabsf(accNorm - 1.0f);

  if (accNorm > 0.01f && accDeviation < ACCEL_REJECT_BAND) {
    float trust = 1.0f - constrain(accDeviation / ACCEL_TRUST_BAND, 0.0f, 1.0f);
    ax/=accNorm; ay/=accNorm; az/=accNorm;
    float f0 = 2.0f*(q.q1*q.q3 - q.q0*q.q2) - ax;
    float f1 = 2.0f*(q.q0*q.q1 + q.q2*q.q3) - ay;
    float f2 = 2.0f*(0.5f - q.q1*q.q1 - q.q2*q.q2) - az;

    float g0 = -2.0f*q.q2*f0 + 2.0f*q.q1*f1;
    float g1 =  2.0f*q.q3*f0 + 2.0f*q.q0*f1 - 4.0f*q.q1*f2;
    float g2 = -2.0f*q.q0*f0 + 2.0f*q.q3*f1 - 4.0f*q.q2*f2;
    float g3 =  2.0f*q.q1*f0 + 2.0f*q.q2*f1;

    float gn = sqrtf(g0*g0+g1*g1+g2*g2+g3*g3);
    if (gn > 1e-9f) { g0/=gn; g1/=gn; g2/=gn; g3/=gn; }

    float beta = MADGWICK_BETA * trust;
    qDot0 -= beta*g0;
    qDot1 -= beta*g1;
    qDot2 -= beta*g2;
    qDot3 -= beta*g3;
  }

  q.q0 += qDot0*dt; q.q1 += qDot1*dt; q.q2 += qDot2*dt; q.q3 += qDot3*dt;
  float n = sqrtf(q.q0*q.q0+q.q1*q.q1+q.q2*q.q2+q.q3*q.q3);
  if (n > 1e-9f) { q.q0/=n; q.q1/=n; q.q2/=n; q.q3/=n; }
}

// ================================================================
//  ZUPT/ZARU (Zero-Velocity / Zero-Angular-Rate Update)
// ================================================================
// One step per IMU per 100Hz tick. While gyro magnitude stays below
// ZUPT_GYRO_THRESH_DPS and accelTrust() stays high (ruling out free-fall or
// a mid-rep directional-reversal dip) for ZUPT_DWELL_MS, commits a hard
// overwrite of `bias` with the raw-gyro average over that window - the true
// angular rate during a confirmed-still window is exactly zero on all three
// axes, so this average IS the bias, including the yaw (z) axis that the
// Mahony integral feedback can never reach (see accelTrust/mahonyUpdate
// comments). Returns true exactly once, on the tick a correction commits.
bool zuptStep(ZuptState &z, MahonyBias &bias, const ImuReading &r,
              float accNorm, float gravBase, float emgEnv, unsigned long nowMs) {
  // Stillness must be judged on the BIAS-CORRECTED rate, not the raw rate.
  // The MPU6050's zero-rate offset can be many deg/s (datasheet allows ~+/-20),
  // so raw |gyro| at rest sits well above ZUPT_GYRO_THRESH_DPS - the detector
  // would then NEVER fire on that sensor, its yaw bias (which only ZUPT can
  // correct) would never be re-zeroed, and it would drift with temperature.
  // Subtracting the current bias estimate first makes "still" mean "true rate
  // ~= 0". The window below still sums the RAW gyro for the new bias estimate,
  // since at genuine rest the raw average IS the bias.
  float cgx = r.gx - bias.x, cgy = r.gy - bias.y, cgz = r.gz - bias.z;
  float gyroMag = sqrtf(cgx*cgx + cgy*cgy + cgz*cgz);
  float trust = accelTrust(accNorm, gravBase);
  // EMG gate: only accept 'rest' when the muscle is relaxed. This is what
  // separates a genuine between-rep rest from a momentary mid-rep slow-down
  // (the turnaround), where the limb is briefly slow but the muscle is loaded.
  bool sampleIsStill = (gyroMag < ZUPT_GYRO_THRESH_DPS) && (trust >= ZUPT_ACCEL_TRUST_MIN) && (emgEnv < emgRestThreshold);

  if (nowMs < z.refractoryUntilMs || !sampleIsStill) {
    z.stillCandidate = false;
    z.sampleCount = 0;
    return false;
  }

  if (!z.stillCandidate) {
    z.stillCandidate = true;
    z.candidateStartMs = nowMs;
    z.sumGx = z.sumGy = z.sumGz = 0;
    z.sampleCount = 0;
  }

  z.sumGx += r.gx; z.sumGy += r.gy; z.sumGz += r.gz;
  z.sampleCount++;

  if (nowMs - z.candidateStartMs < ZUPT_DWELL_MS) return false;

  // Soft update (blend), not a hard overwrite: even if a bad window slips past
  // all gates, it only nudges the bias instead of stomping the whole estimate -
  // that hard overwrite is what made ZUPT 'reset randomly' and wreck a rep.
  float avgX = (float)(z.sumGx / z.sampleCount);
  float avgY = (float)(z.sumGy / z.sampleCount);
  float avgZ = (float)(z.sumGz / z.sampleCount);
  bias.x += ZUPT_BLEND * (avgX - bias.x);
  bias.y += ZUPT_BLEND * (avgY - bias.y);
  bias.z += ZUPT_BLEND * (avgZ - bias.z);

  z.refractoryUntilMs = nowMs + ZUPT_REFRACTORY_MS;
  z.stillCandidate = false;
  z.sampleCount = 0;
  return true;
}

// ================================================================
//  MAHONY AHRS (with integral gyro-bias feedback)
// ================================================================
// Replaces madgwickUpdate + the old adaptBiasIfStationary heuristic: bias
// is now a continuously-estimated state (mahonyBias1/2) updated by Ki times
// the (trust-weighted) error between measured and estimated gravity, every
// sample, rather than gated behind an explicit "is this stationary" check.
// Scaling the integral by the same accelTrust() used for the proportional
// term is what stops it winding up against real exercise motion - error
// only arises from accel disagreement, which is already suppressed during
// a rep (see accelTrust above).
void mahonyUpdate(Quaternion &q, MahonyBias &bias, float Ki,
                   float gx, float gy, float gz,
                   float ax, float ay, float az, float gravBase, float dt) {
  float accNorm = sqrtf(ax*ax + ay*ay + az*az);
  float trust = accelTrust(accNorm, gravBase);

  float ex = 0.0f, ey = 0.0f, ez = 0.0f;
  if (trust > 0.0f) {
    ax /= accNorm; ay /= accNorm; az /= accNorm;
    // Estimated gravity direction (body frame) from the current orientation.
    float vx = 2.0f*(q.q1*q.q3 - q.q0*q.q2);
    float vy = 2.0f*(q.q0*q.q1 + q.q2*q.q3);
    float vz = q.q0*q.q0 - q.q1*q.q1 - q.q2*q.q2 + q.q3*q.q3;
    // Error = measured x estimated gravity (body-frame rotation needed to
    // align the two) - this is Mahony's correction vector.
    ex = (ay*vz - az*vy);
    ey = (az*vx - ax*vz);
    ez = (ax*vy - ay*vx);
  }

  // Integral term: bias creeps toward whatever steady-state error remains,
  // converging over many seconds (governed by Ki) rather than snapping to
  // any single sample's noise.
  bias.x += Ki * trust * ex * dt;
  bias.y += Ki * trust * ey * dt;
  bias.z += Ki * trust * ez * dt;

  // Gyro rate corrected by the live bias estimate plus the proportional
  // (fast) correction term, both trust-weighted, then converted to rad/s.
  float gxc = (gx - bias.x + MAHONY_KP * trust * ex) * DEG2RAD;
  float gyc = (gy - bias.y + MAHONY_KP * trust * ey) * DEG2RAD;
  float gzc = (gz - bias.z + MAHONY_KP * trust * ez) * DEG2RAD;

  float qDot0 = 0.5f*(-q.q1*gxc - q.q2*gyc - q.q3*gzc);
  float qDot1 = 0.5f*( q.q0*gxc + q.q2*gzc - q.q3*gyc);
  float qDot2 = 0.5f*( q.q0*gyc - q.q1*gzc + q.q3*gxc);
  float qDot3 = 0.5f*( q.q0*gzc + q.q1*gyc - q.q2*gxc);

  q.q0 += qDot0*dt; q.q1 += qDot1*dt; q.q2 += qDot2*dt; q.q3 += qDot3*dt;
  float n = sqrtf(q.q0*q.q0+q.q1*q.q1+q.q2*q.q2+q.q3*q.q3);
  if (n > 1e-9f) { q.q0/=n; q.q1/=n; q.q2/=n; q.q3/=n; }
}

// -- Complementary filter: gravity-referenced pitch & roll (deg) ------------
// accel gives the ABSOLUTE tilt (drift-free but noisy during motion); the gyro
// gives smooth short-term change (but drifts). Blend: integrate the gyro each
// tick, then pull slowly back toward the accel tilt, weighted by how gravity-
// like the accel currently is (accelTrust rejects hard-acceleration samples).
// Because the accel re-anchors every sample, pitch/roll NEVER accumulate drift,
// and any gyro axis/sign mismatch degrades smoothing at worst - it cannot cause
// run-away. If a segment's motion feels laggy or backwards, flip the sign of
// its gx/gy term below; the accel term will keep it correct regardless.
void updateTilt(Tilt &t, const ImuReading &r, const GyroBias &b, float dt) {
  float accNorm  = sqrtf(r.ax*r.ax + r.ay*r.ay + r.az*r.az);
  // Accel-dropout guard. A valid gravity sample has magnitude near 1 g (in the
  // sensor's own units). Near-zero means the accelerometer has fallen into
  // power-down or lost its connection - seen in the field as |a2| -> 0.00 right
  // after a bend. FREEZE the estimate here instead of letting the gyro
  // integrate open-loop into a runaway drift; loop()'s watchdog re-inits the
  // sensor and we re-seed cleanly (t.inited=false) once real gravity returns.
  if (accNorm < 0.5f || accNorm > 1.7f) return;

  float accRoll  = atan2f(r.ay, r.az) * 180.0f / PI;
  // Signed az (NOT hypot) so pitch has a genuine, non-folding +-180 range.
  // These come purely from the accel DIRECTION, so they are correct even if
  // the accel's overall scale is off - atan2 ignores a common scale factor.
  float accPitch = atan2f(-r.ax, r.az) * 180.0f / PI;

  if (!t.inited) {
    t.roll = accRoll; t.pitch = accPitch; t.accBase = accNorm; t.inited = true; return;
  }

  // Self-calibrating gravity magnitude: converges to whatever 1 g actually
  // reads as on THIS sensor. The motion gate below compares against this,
  // never against a hard-coded 1.0 - so a wrong full-scale or an off-nominal
  // sensor can no longer silently disable the correction (which is what left
  // IMU2 running open-loop on the gyro and drifting without ever snapping
  // back to straight).
  t.accBase = 0.995f * t.accBase + 0.005f * accNorm;

  // Trust the accel unless its magnitude departs from that baseline - i.e.
  // reject only genuine linear-acceleration transients during a fast rep.
  // Relative test => scale-invariant.
  float dev   = fabsf(accNorm - t.accBase) / (t.accBase + 1e-6f);
  float trust = 1.0f - constrain(dev / 0.20f, 0.0f, 1.0f);

  // Gyro adds short-term smoothing (mainly while trust is low, mid-motion).
  t.roll  += (r.gx - b.x) * dt;
  t.pitch += (r.gy - b.y) * dt;

  // STRONG accel-dominant correction. k up to ~0.15 (~65 ms time constant):
  // the accel DIRECTION essentially always wins at rest, so nothing can
  // accumulate and a wrong gyro axis/sign can only cause brief mid-rep lag,
  // never a persistent runaway. Delta wrapped to the shortest arc so a pose
  // sitting near the +-180 seam can't get stuck a full lap off. The state
  // itself is left unwrapped on purpose (jointAngle is a difference of two
  // such values; wrapping the state would make it jump 360 deg at the seam).
  float k = 0.15f * trust;

  float dRoll = accRoll - fmodf(t.roll, 360.0f);
  while (dRoll > 180.0f)  dRoll -= 360.0f;
  while (dRoll <= -180.0f) dRoll += 360.0f;
  t.roll += k * dRoll;

  float dPitch = accPitch - fmodf(t.pitch, 360.0f);
  while (dPitch > 180.0f)  dPitch -= 360.0f;
  while (dPitch <= -180.0f) dPitch += 360.0f;
  t.pitch += k * dPitch;
}

void quaternionToEuler(const Quaternion &q, float &roll, float &pitch, float &yaw) {
  roll = atan2f(2.0f*(q.q0*q.q1+q.q2*q.q3), 1.0f-2.0f*(q.q1*q.q1+q.q2*q.q2)) * 180.0f/PI;
  float sinp = 2.0f*(q.q0*q.q2 - q.q3*q.q1);
  pitch = (fabsf(sinp)>=1.0f) ? copysignf(90.0f,sinp) : asinf(sinp)*180.0f/PI;
  yaw = atan2f(2.0f*(q.q0*q.q3+q.q1*q.q2), 1.0f-2.0f*(q.q2*q.q2+q.q3*q.q3)) * 180.0f/PI;
}

Quaternion quatMultiply(const Quaternion &a, const Quaternion &b) {
  Quaternion r;
  r.q0 = a.q0*b.q0 - a.q1*b.q1 - a.q2*b.q2 - a.q3*b.q3;
  r.q1 = a.q0*b.q1 + a.q1*b.q0 + a.q2*b.q3 - a.q3*b.q2;
  r.q2 = a.q0*b.q2 - a.q1*b.q3 + a.q2*b.q0 + a.q3*b.q1;
  r.q3 = a.q0*b.q3 + a.q1*b.q2 - a.q2*b.q1 + a.q3*b.q0;
  return r;
}
Quaternion quatConjugate(const Quaternion &a) { return {a.q0,-a.q1,-a.q2,-a.q3}; }

// Angle (degrees) represented by a relative/delta quaternion - the shortest-
// path magnitude, sign-agnostic (matches the original full-quaternion
// approach: fabsf(q0) picks whichever of the two equivalent quaternion
// representations of the same rotation has the smaller angle).
float relativeAngleDeg(const Quaternion &q) {
  return 2.0f * acosf(constrain(fabsf(q.q0), -1.0f, 1.0f)) * 180.0f / PI;
}

float vecDot(const Vec3 &a, const Vec3 &b) { return a.x*b.x + a.y*b.y + a.z*b.z; }

// Drift-free joint-angle proxy: the angle between the two segments' gravity
// directions (each accelerometer points along gravity at rest). No integration,
// no gyro, no hinge-axis calibration, no yaw -> it CANNOT drift. Noisy during
// fast motion (linear acceleration adds to gravity), so the caller trust-weights
// and low-passes it. For the AI, use its per-rep RANGE (max-min), which is
// offset-free and needs no calibration. Returns -1 if a sample is invalid.
float accelAngleBetween(const ImuReading &a, const ImuReading &b) {
  float na = sqrtf(a.ax*a.ax + a.ay*a.ay + a.az*a.az);
  float nb = sqrtf(b.ax*b.ax + b.ay*b.ay + b.az*b.az);
  if (na < 1e-3f || nb < 1e-3f) return -1.0f;
  float dot = (a.ax*b.ax + a.ay*b.ay + a.az*b.az) / (na * nb);
  dot = constrain(dot, -1.0f, 1.0f);
  return acosf(dot) * 180.0f / PI;   // 0 = segments aligned
}

Vec3 vecNormalize(Vec3 v) {
  float n = sqrtf(v.x*v.x + v.y*v.y + v.z*v.z);
  if (n < 1e-9f) return {0, 0, 0};
  return {v.x/n, v.y/n, v.z/n};
}

// -- Swing/twist joint angle (replaces the old yaw-free approach) --------
// The previous fix for yaw drift (jointAngleYawFree, removed) zeroed each
// IMU's own world-frame yaw *before* differencing the two orientations.
// That's not the same thing as "the true 3D angle between the segments,
// minus only the unobservable part" - it makes the result depend on which
// way the whole limb happens to be pointing in the room, not just on how
// much the joint bent. That's what produced very different measured
// ranges between the left and right bands for the same physical motion,
// even with mounting confirmed identical between them.
//
// The fix: take the genuine relative orientation between the two segments
// (qRel = conjugate(q1)*q2, no per-IMU yaw zeroing - this is already
// orientation-independent, since any common rotation of the whole limb
// cancels out of a relative quaternion), then decompose THAT into a twist
// component (rotation about the joint's own calibrated hinge axis - this
// is where independent gyro yaw-drift between the two IMUs actually shows
// up, since real hinge joints don't twist about their own bend axis) and
// a swing component (the genuine flexion/extension). Reporting only the
// swing magnitude keeps the real signal while discarding the drift.
float swingAngleDeg(const Quaternion &qRel, const Vec3 &axis) {
  Vec3 v = {qRel.q1, qRel.q2, qRel.q3};
  float dot = vecDot(v, axis);
  Vec3 proj = {axis.x*dot, axis.y*dot, axis.z*dot};

  Quaternion twist = {qRel.q0, proj.x, proj.y, proj.z};
  float tn = sqrtf(twist.q0*twist.q0 + twist.q1*twist.q1 + twist.q2*twist.q2 + twist.q3*twist.q3);
  if (tn < 1e-6f) {
    // qRel is a near-180 deg rotation exactly perpendicular to the hinge
    // axis - twist is undefined here, so treat it as identity and let all
    // of qRel show up as swing rather than dividing by ~0.
    twist = {1, 0, 0, 0};
  } else {
    twist.q0 /= tn; twist.q1 /= tn; twist.q2 /= tn; twist.q3 /= tn;
  }

  Quaternion swing = quatMultiply(qRel, quatConjugate(twist));
  return relativeAngleDeg(swing);
}

// -- Twist joint angle (THIS is the flexion angle, replaces swingAngleDeg) ----
// A 1-DOF hinge (elbow, knee) bends *about* its hinge axis - in a swing/twist
// decomposition, rotation about the axis is the TWIST component, not the swing.
// The old code reported swing, which is the perpendicular wobble/drift and is
// ~0 for real flexion (verified: a 150 deg bend gave swing=0, twist=150). That
// single inversion caused the tiny angle range, the run-to-run inconsistency,
// and the master/slave disagreement.
//
// Returns a SIGNED, monotonic angle (deg): 0 at the calibrated "straight"
// pose, growing toward the anatomical flexion limit, negative for hyper-
// extension past straight. Because the flexion lives here and off-axis gyro
// drift lands in the (discarded) swing term, this is also far more drift-
// immune than reporting the full relative-angle magnitude.
float twistAngleDeg(const Quaternion &qRel, const Vec3 &axis) {
  float dot = qRel.q1*axis.x + qRel.q2*axis.y + qRel.q3*axis.z;  // v . hingeAxis
  float ang = 2.0f * atan2f(dot, qRel.q0) * 180.0f / PI;
  while (ang > 180.0f)   ang -= 360.0f;   // wrap to (-180, 180]
  while (ang <= -180.0f) ang += 360.0f;
  return ang;
}

Quaternion eulerToQuat(float rollDeg, float pitchDeg, float yawDeg) {
  float cr = cosf(rollDeg  * DEG2RAD * 0.5f), sr = sinf(rollDeg  * DEG2RAD * 0.5f);
  float cp = cosf(pitchDeg * DEG2RAD * 0.5f), sp = sinf(pitchDeg * DEG2RAD * 0.5f);
  float cy = cosf(yawDeg   * DEG2RAD * 0.5f), sy = sinf(yawDeg   * DEG2RAD * 0.5f);
  Quaternion q;
  q.q0 = cr*cp*cy + sr*sp*sy;
  q.q1 = sr*cp*cy - cr*sp*sy;
  q.q2 = cr*sp*cy + sr*cp*sy;
  q.q3 = cr*cp*sy - sr*sp*cy;
  return q;
}

// Start the filter already aligned to gravity so there is no multi-second
// "settling" ramp on power-up.
void seedOrientationFromAccel(uint8_t addr, Quaternion &q, bool (*readFn)(uint8_t, ImuReading&)) {
  ImuReading r;
  if (!readFn(addr, r)) return;   // leave q at its identity default if the seed read fails
  float n = sqrtf(r.ax*r.ax + r.ay*r.ay + r.az*r.az);
  if (n < 0.01f) return;
  float ax = r.ax/n, ay = r.ay/n, az = r.az/n;
  float roll  = atan2f(ay, az) * 180.0f / PI;
  float pitch = atan2f(-ax, sqrtf(ay*ay + az*az)) * 180.0f / PI;
  q = eulerToQuat(roll, pitch, 0.0f);
}

// -- Hinge-axis calibration ------------------------------------------
// Determines the joint's actual bend axis (in the relative IMU1<-IMU2
// frame swingAngleDeg operates in) by watching the relative orientation
// change while the user moves the joint through its range. For a true
// 1-DOF hinge, the relative-rotation axis between ANY two sufficiently-
// different poses is the same (up to sign) - so this doesn't need a
// precise "fully extended"/"fully flexed" protocol, just enough real
// motion to get a clean axis estimate.
//
// Triggered on-demand from the app (CMD_TARGET_CALIBRATE_*) rather than
// blind at boot - a fixed boot-time timer has no way to know whether the
// user has actually started moving yet, and missing that window silently
// falls back to the default axis, which under-reports the true swing (the
// real motion gets misattributed as twist about the wrong axis). The app
// prompts "hold straight" then "now bend" and calls startHingeCalibration()
// right as the bend prompt appears, so this window lines up with real
// motion. Sampling happens from inside the normal IMU loop tick below
// (non-blocking) so BLE/EMG/ESP-NOW keep running during the ~5s window.
#define HINGE_CAL_MS        5000   // window to move the joint through its range
// A weak/partial bend during the window produces a noisy axis estimate -
// when the calibrated axis is off from the true joint axis, real motion
// gets misattributed as "twist" and discarded, under-reporting the true
// range of motion. Raised from 15 to demand a fuller motion before trusting
// the result, rather than silently accepting a low-quality axis.
#define HINGE_CAL_MIN_SWING 45.0f

void startHingeCalibration() {
  // Phase 1 (CAL_SETTLE): the user holds the joint STRAIGHT and STILL. We do NOT
  // lock the straight-zero on this instant anymore - instead stepHingeCalibration()
  // waits for confirmed stillness on BOTH IMUs and captures straightQRel averaged
  // over the still dwell. This is the fix for the straight-zero being wrong after
  // the units have sat idle: the old code snapshotted qRel the exact millisecond
  // the BLE command landed, so any gyro warm-up / independent yaw drift present at
  // that instant became the "straight" reference. Phase 2 (CAL_BEND) then runs the
  // ~5 s window that derives the hinge axis. BLE/ESP-NOW/EMG keep running throughout.
  calibrationActive  = true;
  calPhase           = CAL_SETTLE;
  calSettleStartMs   = millis();
  calStillStartMs    = 0;
  calStraightAccum   = {0, 0, 0, 0};
  calStraightCount   = 0;
  // Provisional seed so any read during the settle window is never garbage;
  // replaced the moment stillness is confirmed (or the settle window times out).
  calQRelStart       = quatMultiply(quatConjugate(qIMU1), qIMU2);
  straightQRel       = calQRelStart;
  calBestSeparation  = 0.0f;
  calBestB           = calQRelStart;
  Serial.println("Calibration: hold STRAIGHT and keep STILL - capturing zero...");
}

// Lock the straight-zero reference (averaged over the confirmed-still dwell),
// then start the bend window. Called from stepHingeCalibration() once stillness
// is confirmed, or when the settle window times out (best-effort capture).
static void commitStraightAndStartBend(bool timedOut) {
  if (calStraightCount > 0) {
    Quaternion s = { calStraightAccum.q0 / (float)calStraightCount,
                     calStraightAccum.q1 / (float)calStraightCount,
                     calStraightAccum.q2 / (float)calStraightCount,
                     calStraightAccum.q3 / (float)calStraightCount };
    float n = sqrtf(s.q0*s.q0 + s.q1*s.q1 + s.q2*s.q2 + s.q3*s.q3);
    if (n > 1e-6f) { s.q0/=n; s.q1/=n; s.q2/=n; s.q3/=n; }
    calQRelStart = s;
  } else {
    calQRelStart = quatMultiply(quatConjugate(qIMU1), qIMU2);
  }
  straightQRel       = calQRelStart;   // straight zero is locked HERE, not at command arrival
  calBestSeparation  = 0.0f;
  calBestB           = calQRelStart;
  calPhase           = CAL_BEND;
  calibrationStartMs = millis();       // the 5 s bend window only starts AFTER straight is locked
  if (timedOut)
    Serial.println("Straight zero captured (settle timed out - try to hold stiller) - now BEND through full range for ~5 s...");
  else
    Serial.println("Straight zero captured (still) - now BEND through full range for ~5 s...");
}

// Called once per IMU tick from loop() while calibrationActive. In CAL_SETTLE it
// watches for stillness and averages the straight pose; in CAL_BEND it tracks
// whichever pose is farthest from straight and derives the hinge axis when the
// window elapses.
void stepHingeCalibration() {
  if (calPhase == CAL_SETTLE) {
    // Stillness = both gyro magnitudes low AND both accels trusted as a clean
    // gravity reference (rejects mid-motion / free-fall samples). Reuses the same
    // thresholds the ZUPT rest-detector uses elsewhere.
    float g1 = sqrtf(imu1.gx*imu1.gx + imu1.gy*imu1.gy + imu1.gz*imu1.gz);
    float g2 = sqrtf(imu2.gx*imu2.gx + imu2.gy*imu2.gy + imu2.gz*imu2.gz);
    bool still = (g1 < CAL_SETTLE_GYRO_DPS) && (g2 < CAL_SETTLE_GYRO_DPS) &&
                 (accelTrust(accNorm1, gravBase1) >= ZUPT_ACCEL_TRUST_MIN) &&
                 (accelTrust(accNorm2, gravBase2) >= ZUPT_ACCEL_TRUST_MIN);

    if (still) {
      unsigned long nowMs = millis();
      if (calStillStartMs == 0) {          // still streak just started - reset the accumulator
        calStillStartMs  = nowMs;
        calStraightAccum = {0, 0, 0, 0};
        calStraightCount = 0;
      }
      Quaternion qRel = quatMultiply(quatConjugate(qIMU1), qIMU2);
      // Keep every sample on the same hemisphere as the running sum before adding,
      // so component-wise averaging of these near-identical stills stays valid.
      if (calStraightCount > 0) {
        float dot = qRel.q0*calStraightAccum.q0 + qRel.q1*calStraightAccum.q1 +
                    qRel.q2*calStraightAccum.q2 + qRel.q3*calStraightAccum.q3;
        if (dot < 0.0f) { qRel.q0=-qRel.q0; qRel.q1=-qRel.q1; qRel.q2=-qRel.q2; qRel.q3=-qRel.q3; }
      }
      calStraightAccum.q0 += qRel.q0; calStraightAccum.q1 += qRel.q1;
      calStraightAccum.q2 += qRel.q2; calStraightAccum.q3 += qRel.q3;
      calStraightCount++;

      if (nowMs - calStillStartMs >= CAL_SETTLE_DWELL_MS) {
        commitStraightAndStartBend(false);
        return;
      }
    } else {
      calStillStartMs = 0;                 // motion seen - restart the still streak
    }

    if (millis() - calSettleStartMs >= CAL_SETTLE_TIMEOUT_MS)
      commitStraightAndStartBend(true);    // never fully settled - proceed best-effort
    return;
  }

  // ---- CAL_BEND: derive the hinge axis from the farthest pose seen ----
  Quaternion qRel = quatMultiply(quatConjugate(qIMU1), qIMU2);
  Quaternion delta = quatMultiply(quatConjugate(calQRelStart), qRel);
  float sep = relativeAngleDeg(delta);
  if (sep > calBestSeparation) {
    calBestSeparation = sep;
    calBestB = qRel;
  }

  if (millis() - calibrationStartMs < HINGE_CAL_MS) return;

  calibrationActive = false;
  calPhase = CAL_NONE;
  if (calBestSeparation < HINGE_CAL_MIN_SWING) {
    // Straight zero was already locked in CAL_SETTLE, so it stays updated even
    // when the bend is too weak to re-estimate the axis.
    Serial.println("Hinge-axis calibration: not enough motion seen - keeping previous axis (straight zero still updated).");
    return;
  }

  Quaternion finalDelta = quatMultiply(quatConjugate(calQRelStart), calBestB);
  Vec3 axis = vecNormalize({finalDelta.q1, finalDelta.q2, finalDelta.q3});
  if (axis.x == 0 && axis.y == 0 && axis.z == 0) {
    Serial.println("Hinge-axis calibration: degenerate axis (pure twist, no detectable swing) - keeping previous (straight zero still updated).");
    return;
  }

  hingeAxis = axis;
  // Orient the axis so the calibration bend reads as POSITIVE flexion. The
  // functional-cal axis direction otherwise depends on mounting, which would
  // make one band report +150 deg and the other -150 deg for the same motion.
  if (twistAngleDeg(finalDelta, hingeAxis) < 0.0f) {
    hingeAxis.x = -hingeAxis.x;
    hingeAxis.y = -hingeAxis.y;
    hingeAxis.z = -hingeAxis.z;
  }
  // straightQRel was already locked from the averaged still pose in CAL_SETTLE.
  Serial.printf("Hinge axis calibrated: (%.3f, %.3f, %.3f), max motion seen: %.1f deg\n",
                hingeAxis.x, hingeAxis.y, hingeAxis.z, calBestSeparation);
}

// ================================================================
//  ESP-NOW receive callback (new-style signature, core 3.x)
// ================================================================
void onEspNowRecv(const esp_now_recv_info_t *info, const uint8_t *data, int len) {
  if (len != sizeof(SensorPacket)) return;
  memcpy((void*)&remotePacket, data, sizeof(SensorPacket));
  remoteFresh = true;
}

// ================================================================
//  BLE server callbacks
// ================================================================
class ServerCallbacks : public BLEServerCallbacks {
  void onConnect(BLEServer* s) override { bleConnected = true; }
  void onDisconnect(BLEServer* s) override {
    bleConnected = false;
    BLEDevice::startAdvertising();   // resume advertising after disconnect
  }
};

// Handles writes from the Flutter app: 2 bytes [target, state] - see the
// CMD_TARGET_* defines above for the full target list (motor + calibrate).
class ControlCallbacks : public BLECharacteristicCallbacks {
  void onWrite(BLECharacteristic* c) override {
    String v = c->getValue();
    if (v.length() < 2) return;

    uint8_t target = (uint8_t)v[0];
    uint8_t state  = (uint8_t)v[1];

    if (target == CMD_TARGET_MASTER || target == CMD_TARGET_BOTH) {
      digitalWrite(MOTOR_PIN, state ? HIGH : LOW);
    }
    if (target == CMD_TARGET_SLAVE || target == CMD_TARGET_BOTH) {
      CommandPacket cmd;
      cmd.cmdType = CMD_TYPE_MOTOR;
      cmd.value = state;
      esp_now_send(SLAVE_MAC, (uint8_t*)&cmd, sizeof(cmd));
    }

    if (target == CMD_TARGET_CALIBRATE_MASTER || target == CMD_TARGET_CALIBRATE_BOTH) {
      startHingeCalibration();
    }
    if (target == CMD_TARGET_CALIBRATE_SLAVE || target == CMD_TARGET_CALIBRATE_BOTH) {
      CommandPacket cmd;
      cmd.cmdType = CMD_TYPE_CALIBRATE;
      cmd.value = 0;
      esp_now_send(SLAVE_MAC, (uint8_t*)&cmd, sizeof(cmd));
    }
  }
};

void setupBLE() {
  BLEDevice::init(DEVICE_NAME);
  // BLE MTU is negotiated as min(central's requested MTU, peripheral's own
  // configured MTU) - this library defaults the ESP32's LOCAL MTU to 23
  // bytes regardless of what the phone app requests, which silently
  // truncates the 256-byte CombinedPacket notification down to ~20 usable
  // bytes. Must be called before the connection is established (right after
  // init(), before createServer()/advertising start).
  BLEDevice::setMTU(517);
  pServer = BLEDevice::createServer();
  pServer->setCallbacks(new ServerCallbacks());

  BLEService* pService = pServer->createService(SERVICE_UUID);

  pTelemetryChar = pService->createCharacteristic(
      TELEMETRY_CHAR_UUID,
      BLECharacteristic::PROPERTY_NOTIFY | BLECharacteristic::PROPERTY_READ);
  pTelemetryChar->addDescriptor(new BLE2902());

  pControlChar = pService->createCharacteristic(
      CONTROL_CHAR_UUID,
      BLECharacteristic::PROPERTY_WRITE);
  pControlChar->setCallbacks(new ControlCallbacks());

  pService->start();

  BLEAdvertising* pAdv = BLEDevice::getAdvertising();
  pAdv->addServiceUUID(SERVICE_UUID);
  pAdv->setScanResponse(true);
  pAdv->start();

  Serial.println("BLE advertising started as \"" DEVICE_NAME "\"");
}

void setupEspNow() {
  WiFi.mode(WIFI_STA);
  esp_wifi_set_channel(WIFI_CHANNEL, WIFI_SECOND_CHAN_NONE);

  Serial.print("MASTER MAC: ");
  Serial.println(WiFi.macAddress());

  if (esp_now_init() != ESP_OK) {
    Serial.println("ESP-NOW init failed!");
    return;
  }
  esp_now_register_recv_cb(onEspNowRecv);

  esp_now_peer_info_t peer = {};
  memcpy(peer.peer_addr, SLAVE_MAC, 6);
  peer.channel = WIFI_CHANNEL;
  peer.encrypt = false;
  if (esp_now_add_peer(&peer) != ESP_OK) {
    Serial.println("Failed to add slave as ESP-NOW peer (check SLAVE_MAC)!");
  }
}

// ================================================================
//  SETUP
// ================================================================
void setup() {
  Serial.begin(115200);
  delay(200);

  pinMode(MOTOR_PIN, OUTPUT);
  digitalWrite(MOTOR_PIN, LOW);

  analogReadResolution(12);
  analogSetAttenuation(ADC_11db);

  Wire.begin(I2C_SDA, I2C_SCL);
  Wire.setClock(100000);  // TEMP diagnostic: dropped from 400kHz to test for bus signal-integrity issues
  mpuInit(MPU1_ADDR);       // anchor: tricep / shin
  mpuInit(MPU2_ADDR);       // mover:  forearm / hamstring

  // Drift fix: measure gyro bias + seed orientation. KEEP UNIT STILL HERE.
  Serial.println("Calibrating gyros - keep the unit completely still (~2 s)...");
  calibrateGyro(MPU1_ADDR, bias1, gravBase1, mpuRead);
  calibrateGyro(MPU2_ADDR, bias2, gravBase2, mpuRead);
  seedOrientationFromAccel(MPU1_ADDR, qIMU1, mpuRead);
  seedOrientationFromAccel(MPU2_ADDR, qIMU2, mpuRead);
  Serial.printf("Gyro bias1: %.3f %.3f %.3f | bias2: %.3f %.3f %.3f\n",
                bias1.x, bias1.y, bias1.z, bias2.x, bias2.y, bias2.z);
  Serial.printf("1g baseline: gravBase1=%.3f gravBase2=%.3f (should be near each sensor's resting |a|)\n",
                gravBase1, gravBase2);

  // Seed the Mahony integral term from the boot average so the unit isn't
  // visibly drifting during the first 10-30s while the integral would
  // otherwise be converging up from zero.
  mahonyBias1.x = bias1.x; mahonyBias1.y = bias1.y; mahonyBias1.z = bias1.z;
  mahonyBias2.x = bias2.x; mahonyBias2.y = bias2.y; mahonyBias2.z = bias2.z;

  // Hinge-axis calibration now runs on-demand (CMD_TARGET_CALIBRATE_*),
  // triggered from the app's calibration screen - see startHingeCalibration().
  // hingeAxis stays at its {0,1,0} default until the user runs that step.
  lastImuMicros = micros();

  setupEspNow();
  setupBLE();

  localPacket.unitId = 0;

  Serial.println("Master ready.");
}

// ================================================================
//  MAIN LOOP
// ================================================================
void loop() {
  static unsigned long next_emg_us  = 0;
  static unsigned long next_imu_ms  = 0;
  static unsigned long next_ble_ms  = 0;

  unsigned long now_ms = millis();

  // Bench calibration trigger: send 'c' (or 'C') from the Serial Monitor to run
  // hinge calibration WITHOUT the app. Procedure: hold the joint STRAIGHT, send
  // 'c', then BEND through the full range for ~5 s. Same entry point as the
  // app's BLE/ESP-NOW calibrate command - lets you verify the on-device angle
  // pipeline on the bench (straight should read ~0 deg and 'axis' should leave
  // its (0,1,0) default once a real bend is seen).
  while (Serial.available()) {
    char ch = (char)Serial.read();
    if (ch == 'c' || ch == 'C') { startHingeCalibration(); emgFloorInit = false; }   // re-seed EMG floor for the new muscle/joint
    if (ch == 'l' || ch == 'L') {
      csvLogging = !csvLogging;
      if (csvLogging) Serial.println("# CSV ON  t_ms,a1x,a1y,a1z,g1x,g1y,g1z,a2x,a2y,a2z,g2x,g2y,g2z,jointAngle,accelFlex,offAxis,emg,atRest");
      else            Serial.println("# CSV OFF");
    }
  }

  // Motor is now driven entirely by BLE control-characteristic writes
  // from the Flutter app (see ControlCallbacks::onWrite above) - no
  // local timer logic needed here anymore.

  // -- IMU at 100 Hz, unconditional --------------------------------
  if (now_ms >= next_imu_ms) {
    next_imu_ms = now_ms + IMU_SAMPLE_MS;

    unsigned long nowUs = micros();
    float dt = (nowUs - lastImuMicros) / 1000000.0f;
    lastImuMicros = nowUs;
    if (dt <= 0.0f || dt > 0.5f) dt = 0.01f;

    bool ok1 = mpuRead(MPU1_ADDR, imu1);
    bool ok2 = mpuRead(MPU2_ADDR, imu2);

    accNorm1 = sqrtf(imu1.ax*imu1.ax + imu1.ay*imu1.ay + imu1.az*imu1.az);
    accNorm2 = sqrtf(imu2.ax*imu2.ax + imu2.ay*imu2.ay + imu2.az*imu2.az);

    // Track each IMU's true 1g slowly, folding in only samples already near the
    // baseline so a rep's linear acceleration can't drag the reference. This is
    // what keeps accelTrust peaking at ~1.0 when actually still, so ZUPT fires.
    if (ok1 && accNorm1 > 0.5f && accNorm1 < 1.7f && fabsf(accNorm1 - gravBase1) < 0.25f * gravBase1)
      gravBase1 = 0.995f * gravBase1 + 0.005f * accNorm1;
    if (ok2 && accNorm2 > 0.5f && accNorm2 < 1.7f && fabsf(accNorm2 - gravBase2) < 0.25f * gravBase2)
      gravBase2 = 0.995f * gravBase2 + 0.005f * accNorm2;

    // Full 3D quaternion fusion per IMU (Mahony, accel-referenced with integral
    // gyro-bias feedback). Unlike the 2-axis complementary tilt this replaced,
    // a quaternion has no +-90 deg (az->0) singularity - so IMU2 can swing
    // through its whole range, in any mounting orientation, without the pitch
    // winding that was driving jointAngle to +-700. A failed I2C read leaves
    // imu1/imu2 stale, so skip that sensor's update rather than integrate it.
    if (ok1) mahonyUpdate(qIMU1, mahonyBias1, MAHONY_KI_1,
                          imu1.gx, imu1.gy, imu1.gz, imu1.ax, imu1.ay, imu1.az, gravBase1, dt);
    if (ok2) mahonyUpdate(qIMU2, mahonyBias2, MAHONY_KI_2,
                          imu2.gx, imu2.gy, imu2.gz, imu2.ax, imu2.ay, imu2.az, gravBase2, dt);

    // ZUPT re-zeros each gyro's bias - including the yaw axis the accelerometer
    // can't reach - whenever a sensor is confirmed still. This is what keeps the
    // independent yaw drift between the two IMUs bounded across a long recording;
    // rest briefly between reps/sets to let it fire.
    float emgEnvNow = (float)localPacket.emgEnvelope;   // gate ZUPT on muscle-relaxed

    // --- Diagnostic-only breakdown of the ZUPT AND-gate, per IMU ---------------
    // Duplicates zuptStep()'s own condition checks (using the bias estimate AS OF
    // this tick, before any update) purely to expose which term is blocking. Zero
    // effect on zuptStep()'s actual behavior - read-only shadow of its logic.
    float dgx1 = imu1.gx - mahonyBias1.x, dgy1 = imu1.gy - mahonyBias1.y, dgz1 = imu1.gz - mahonyBias1.z;
    float gyroMag1  = sqrtf(dgx1*dgx1 + dgy1*dgy1 + dgz1*dgz1);
    float trust1    = accelTrust(accNorm1, gravBase1);
    bool  gyroOk1   = gyroMag1 < ZUPT_GYRO_THRESH_DPS;
    bool  trustOk1  = trust1 >= ZUPT_ACCEL_TRUST_MIN;

    float dgx2 = imu2.gx - mahonyBias2.x, dgy2 = imu2.gy - mahonyBias2.y, dgz2 = imu2.gz - mahonyBias2.z;
    float gyroMag2  = sqrtf(dgx2*dgx2 + dgy2*dgy2 + dgz2*dgz2);
    float trust2    = accelTrust(accNorm2, gravBase2);
    bool  gyroOk2   = gyroMag2 < ZUPT_GYRO_THRESH_DPS;
    bool  trustOk2  = trust2 >= ZUPT_ACCEL_TRUST_MIN;

    // EMG is read ONCE and passed to BOTH zuptStep calls below - so emgOk is
    // identical for IMU1 and IMU2 at every instant. If one counter is stuck at 0
    // while the other moves, EMG cannot be why: it's gyroOk/trustOk above that differ.
    bool emgOk = emgEnvNow < emgRestThreshold;
    if (ok1 && zuptStep(zupt1, mahonyBias1, imu1, accNorm1, gravBase1, emgEnvNow, now_ms)) zuptFires1++;
    if (ok2 && zuptStep(zupt2, mahonyBias2, imu2, accNorm2, gravBase2, emgEnvNow, now_ms)) zuptFires2++;

    // MPU6050 #2 (IMU2) accel-dropout watchdog. |a2| collapsing to ~0 means the
    // accelerometer fell into power-down (its config register got cleared -
    // typically a power/wiring glitch during motion). Re-assert its config so
    // it recovers automatically. NOTE: if the dropout is a physical wiring or
    // solder fault, re-init can't help until the connection is fixed - watch
    // for this WARN repeating, which is the tell that it's hardware.
    static int mpu2DeadCount = 0;
    if (ok2 && accNorm2 < 0.25f) {
      if (++mpu2DeadCount == 5) {   // ~50 ms of zero-accel
        mpuInit(MPU2_ADDR);
        seedOrientationFromAccel(MPU2_ADDR, qIMU2, mpuRead);  // clean re-seed once gravity returns
        Serial.println("WARN: IMU2 accel dropout -> re-initialized MPU6050 #2. Check wiring/power.");
      }
    } else {
      mpu2DeadCount = 0;
    }

    // Euler angles are now derived FROM the fused quaternion (for logging / the
    // packet only) - they carry real yaw and no longer feed the joint-angle math.
    quaternionToEuler(qIMU1, roll1, pitch1, yaw1);
    quaternionToEuler(qIMU2, roll2, pitch2, yaw2);

    // Flexion via swing/twist decomposition of the RELATIVE orientation.
    // qRel = conj(q1)*q2 is orientation-independent (any rotation common to both
    // segments - i.e. moving the whole limb - cancels), so sensor mounting
    // orientation no longer matters. Referencing qRel to the straight-pose qRel
    // captured at calibration makes 0 deg = "straight"; twistAngleDeg pulls out
    // the signed rotation about the calibrated hinge axis (the real flexion DOF)
    // while off-axis gyro drift lands in the discarded swing term. Singularity-
    // free and full-range - the packet layout is unchanged.
    Quaternion qRel     = quatMultiply(quatConjugate(qIMU1), qIMU2);
    // Hemisphere-lock: q and -q are the SAME rotation, but conj(q1)*q2 can flip
    // sign between consecutive samples, and that flip makes twistAngleDeg() leap
    // ~360 deg - the 'jointAngle jumps to a big opposite value then returns' bug.
    // Force qRel into the same hemisphere as the previous sample to stay smooth.
    static Quaternion prevQRel = {1, 0, 0, 0};
    if (qRel.q0*prevQRel.q0 + qRel.q1*prevQRel.q1 + qRel.q2*prevQRel.q2 + qRel.q3*prevQRel.q3 < 0.0f) {
      qRel.q0 = -qRel.q0; qRel.q1 = -qRel.q1; qRel.q2 = -qRel.q2; qRel.q3 = -qRel.q3;
    }
    prevQRel = qRel;

    Quaternion qRelZero = quatMultiply(quatConjugate(straightQRel), qRel);
    rawJointAngle = twistAngleDeg(qRel, hingeAxis);      // uncalibrated, for reference

    // Continuous unwrap: even hemisphere-locked, twistAngleDeg wraps at +-180, so
    // track the shortest step from the previous value to keep the reported signal
    // continuous (no +-360 discontinuities into the app or the AI features).
    float jRaw = twistAngleDeg(qRelZero, hingeAxis);     // 0 = calibrated straight
    static float prevJoint = 0.0f; static bool jointInit = false;
    if (calibrationActive) jointInit = false;            // re-anchor after any (re)calibration
    if (!jointInit) { prevJoint = jRaw; jointInit = true; }
    float jStep = jRaw - prevJoint;
    while (jStep >  180.0f) jStep -= 360.0f;
    while (jStep < -180.0f) jStep += 360.0f;
    jointAngle = prevJoint + jStep;
    prevJoint  = jointAngle;

    // Off-axis (frontal-plane) deviation = the SWING left after removing the hinge
    // twist from the relative rotation. The hinge model keeps only the twist
    // (jointAngle) and normally discards this; we expose its magnitude as a
    // valgus / off-plane channel (a clean rep keeps it low and flat; a knee caving
    // in makes it grow with flexion). Magnitude only - signing valgus vs varus
    // needs a frontal-plane reference we don't have without a magnetometer.
    {
      float dproj = qRelZero.q1*hingeAxis.x + qRelZero.q2*hingeAxis.y + qRelZero.q3*hingeAxis.z;
      Quaternion tw = { qRelZero.q0, dproj*hingeAxis.x, dproj*hingeAxis.y, dproj*hingeAxis.z };
      float tn = sqrtf(tw.q0*tw.q0 + tw.q1*tw.q1 + tw.q2*tw.q2 + tw.q3*tw.q3);
      if (tn > 1e-6f) { tw.q0/=tn; tw.q1/=tn; tw.q2/=tn; tw.q3/=tn; }
      else            { tw.q0=1.0f; tw.q1=tw.q2=tw.q3=0.0f; }
      Quaternion sw = quatMultiply(qRelZero, quatConjugate(tw));
      float sww = fabsf(sw.q0); if (sww > 1.0f) sww = 1.0f;
      offAxisDeg = 2.0f * acosf(sww) * 180.0f / PI;
    }

    // Drift-free accel-only joint proxy (angle between the two gravity vectors),
    // trust-weighted low-pass so fast-motion samples don't corrupt it. This is a
    // clean angle channel for the AI that never drifts and needs no calibration.
    float rawAccelFlex = accelAngleBetween(imu1, imu2);
    if (rawAccelFlex >= 0.0f) {
      float tw = 0.5f * (accelTrust(accNorm1, gravBase1) + accelTrust(accNorm2, gravBase2));
      float alpha = 0.25f * tw;   // ~0 when untrusted (freeze through fast motion)
      accelFlexDeg += alpha * (rawAccelFlex - accelFlexDeg);
    }

    // CSV data-logging row (~50 Hz). Logs RAW accel+gyro so features can be
    // recomputed offline if the on-device angle is ever wrong, BOTH angle
    // channels, EMG, and a rest flag. Drift is handled OFFLINE (re-zero per rep).
    if (csvLogging) {
      static unsigned long nextCsvMs = 0;
      if (now_ms >= nextCsvMs) {
        nextCsvMs = now_ms + 20;
        int atRest = ((float)localPacket.emgEnvelope < emgRestThreshold) ? 1 : 0;
        Serial.printf("%lu,%.3f,%.3f,%.3f,%.1f,%.1f,%.1f,%.3f,%.3f,%.3f,%.1f,%.1f,%.1f,%.2f,%.2f,%.2f,%d,%d\n",
          (unsigned long)now_ms,
          imu1.ax, imu1.ay, imu1.az, imu1.gx, imu1.gy, imu1.gz,
          imu2.ax, imu2.ay, imu2.az, imu2.gx, imu2.gy, imu2.gz,
          jointAngle, accelFlexDeg, offAxisDeg, (int)localPacket.emgEnvelope, atRest);
      }
    }

    // Advance the non-blocking hinge-axis calibration, if one is running.
    if (calibrationActive) stepHingeCalibration();

    static unsigned long nextDiagMs = 0;
    if (!csvLogging && now_ms >= nextDiagMs) {
      nextDiagMs = now_ms + 1000;
      Serial.printf("pitch1=%.1f roll1=%.1f | pitch2=%.1f roll2=%.1f | jointAngle=%.1f (raw %.1f) | axis=(%.2f,%.2f,%.2f)%s | |a1|=%.2f |a2|=%.2f\n",
                    pitch1, roll1, pitch2, roll2, jointAngle, rawJointAngle,
                    hingeAxis.x, hingeAxis.y, hingeAxis.z,
                    calPhase == CAL_SETTLE ? " CAL-SETTLE" :
                    calPhase == CAL_BEND   ? " CAL-BEND"   : "",
                    accNorm1, accNorm2);
      Serial.printf("  raw1 a=(%.2f,%.2f,%.2f) g=(%.1f,%.1f,%.1f) | raw2 a=(%.2f,%.2f,%.2f) g=(%.1f,%.1f,%.1f)\n",
                    imu1.ax, imu1.ay, imu1.az, imu1.gx, imu1.gy, imu1.gz,
                    imu2.ax, imu2.ay, imu2.az, imu2.gx, imu2.gy, imu2.gz);
      // Drift-diagnostic line: mBias.z is the live YAW bias (the axis only ZUPT can
      // fix); grav = self-calibrated 1g; zuptFires should tick up whenever you rest.
      // If jointAngle stays flat at rest AND zuptFires increments, the fix is working.
      Serial.printf("  emgFloor=%.0f emgThresh=%.0f | offAxis=%.1f\n", emgRestFloor, emgRestThreshold, offAxisDeg);
      // Per-IMU ZUPT gate breakdown: which of gyro/trust/EMG is blocking each IMU.
      // gyroMag in deg/s (compare to ZUPT_GYRO_THRESH_DPS=3.0), trust in 0..1
      // (need >= ZUPT_ACCEL_TRUST_MIN=0.6). emgOk is SHARED - identical for both.
      Serial.printf("  IMU1: gyro=%.2f(%s) trust=%.2f(%s) | IMU2: gyro=%.2f(%s) trust=%.2f(%s) | emgOk=%s\n",
                    gyroMag1, gyroOk1 ? "OK " : "BAD", trust1, trustOk1 ? "OK " : "BAD",
                    gyroMag2, gyroOk2 ? "OK " : "BAD", trust2, trustOk2 ? "OK " : "BAD",
                    emgOk ? "OK" : "BAD");
      Serial.printf("  mBias1=(%.2f,%.2f,%.2f) mBias2=(%.2f,%.2f,%.2f) | grav=(%.3f,%.3f) | zuptFires=(%lu,%lu)\n",
                    mahonyBias1.x, mahonyBias1.y, mahonyBias1.z,
                    mahonyBias2.x, mahonyBias2.y, mahonyBias2.z,
                    gravBase1, gravBase2,
                    (unsigned long)zuptFires1, (unsigned long)zuptFires2);
    }

    localPacket.timestamp_ms = now_ms;
    localPacket.imu1_roll = roll1; localPacket.imu1_pitch = pitch1; localPacket.imu1_yaw = yaw1;
    localPacket.imu1_q0 = qIMU1.q0; localPacket.imu1_q1 = qIMU1.q1;
    localPacket.imu1_q2 = qIMU1.q2; localPacket.imu1_q3 = qIMU1.q3;
    localPacket.imu2_roll = roll2; localPacket.imu2_pitch = pitch2; localPacket.imu2_yaw = yaw2;
    localPacket.imu2_q0 = qIMU2.q0; localPacket.imu2_q1 = qIMU2.q1;
    localPacket.imu2_q2 = qIMU2.q2; localPacket.imu2_q3 = qIMU2.q3;
    localPacket.jointAngle = jointAngle;
    localPacket.imu1_ax = imu1.ax; localPacket.imu1_ay = imu1.ay; localPacket.imu1_az = imu1.az;
    localPacket.imu1_gx = imu1.gx; localPacket.imu1_gy = imu1.gy; localPacket.imu1_gz = imu1.gz;
    localPacket.imu2_ax = imu2.ax; localPacket.imu2_ay = imu2.ay; localPacket.imu2_az = imu2.az;
    localPacket.imu2_gx = imu2.gx; localPacket.imu2_gy = imu2.gy; localPacket.imu2_gz = imu2.gz;
  }

  // -- EMG at 1 kHz --------------------------------------------------
  unsigned long now_us = micros();
  if (now_us >= next_emg_us) {
    next_emg_us = now_us + SAMPLE_US;

    int   raw = analogRead(EMG_PIN);
    float hp  = highpass((float)raw);
    float bp  = lowpass(hp);
    float nch = notch60(bp);
    float env = envelope(nch);

    // Adaptive relaxed-EMG floor: seeds on the first sample, then eases DOWN
    // quickly to follow the true resting level and creeps UP slowly so a
    // contraction's brief low samples don't drag it. Self-calibrates per muscle,
    // so ZUPT's rest gate works on legs and arms alike without a hand-tuned number.
    if (!emgFloorInit) { emgRestFloor = env; emgFloorInit = true; }
    else if (env < emgRestFloor) emgRestFloor += EMG_FLOOR_DOWN * (env - emgRestFloor);
    else                         emgRestFloor += EMG_FLOOR_UP   * (env - emgRestFloor);
    emgRestThreshold = emgRestFloor * EMG_REST_MULT + EMG_REST_ADD;

    localPacket.emgRaw      = raw;
    localPacket.emgNotched  = (int)nch;
    localPacket.emgEnvelope = (int)env;
    localPacket.flexing     = (env > FLEX_THRESHOLD) ? 1 : 0;
  }

  // -- BLE notify at 100 Hz, combining master + latest slave data --
  if (bleConnected && now_ms >= next_ble_ms) {
    next_ble_ms = now_ms + BLE_NOTIFY_MS;

    CombinedPacket pkt;
    pkt.seq    = notifySeq++;
    pkt.master = localPacket;
    pkt.slave  = remotePacket;   // last value received over ESP-NOW (stale-safe; slave keeps sending at 100Hz)

    pTelemetryChar->setValue((uint8_t*)&pkt, sizeof(pkt));
    pTelemetryChar->notify();
  }
}
