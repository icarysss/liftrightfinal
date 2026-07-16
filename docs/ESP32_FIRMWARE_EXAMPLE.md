# ESP32-C3 Arduino Firmware Example

This is a complete, working example for the ESP32-C3 microcontroller that reads IMU sensors and broadcasts via BLE.

## Complete Arduino Sketch

```cpp
#include <Wire.h>
#include <BLEDevice.h>
#include <BLEServer.h>
#include <BLEUtils.h>
#include <BLE2902.h>
#include "MPU9250.h"  // Install via Library Manager: "MPU9250" by Hideaki Tai

// ============================================================================
// BLE Configuration
// ============================================================================

#define SERVICE_UUID "180A"              // Device Information Service (standard)
#define CHARACTERISTIC_UUID "2A58"       // Heart Rate Measurement (we repurpose for IMU)

BLECharacteristic *pCharacteristic = nullptr;
BLEServer *pServer = nullptr;
bool deviceConnected = false;
bool oldDeviceConnected = false;

// ============================================================================
// IMU Configuration
// ============================================================================

MPU9250 imu(Wire, 0x68);  // I2C address (adjust if different)
float accelX = 0, accelY = 0, accelZ = 0;
float gyroX = 0, gyroY = 0, gyroZ = 0;
float magX = 0, magY = 0, magZ = 0;
float temperature = 0;

// ============================================================================
// BLE Server Callbacks
// ============================================================================

class MyServerCallbacks : public BLEServerCallbacks {
  void onConnect(BLEServer *pServer) {
    deviceConnected = true;
    Serial.println("🔗 Client connected");
  }

  void onDisconnect(BLEServer *pServer) {
    deviceConnected = false;
    Serial.println("🔌 Client disconnected");
  }
};

// ============================================================================
// Setup Function
// ============================================================================

void setup() {
  // Initialize Serial
  Serial.begin(115200);
  delay(1000);
  Serial.println("\n\n=== LiftRight ESP32-C3 Sensor ===");
  
  // Initialize I2C for IMU
  Serial.println("📡 Initializing I2C...");
  Wire.begin();
  delay(100);
  
  // Initialize IMU
  Serial.println("📊 Initializing IMU (MPU9250)...");
  int status = imu.begin();
  if (status < 0) {
    Serial.print("❌ IMU initialization failed with code: ");
    Serial.println(status);
    while (1) {
      digitalWrite(LED_BUILTIN, !digitalRead(LED_BUILTIN));
      delay(500);
    }
  }
  Serial.println("✅ IMU initialized successfully");
  
  // Set IMU output data rate
  imu.setAccelRange(MPU9250::ACCEL_RANGE_16G);
  imu.setGyroRange(MPU9250::GYRO_RANGE_2000DPS);
  
  // Initialize BLE
  Serial.println("🔋 Initializing BLE...");
  setupBLE();
  Serial.println("✅ BLE initialized");
  
  Serial.println("🚀 System ready - waiting for connection...");
}

// ============================================================================
// Main Loop
// ============================================================================

void loop() {
  // Handle BLE disconnection/reconnection
  if (!deviceConnected && oldDeviceConnected) {
    delay(500);
    pServer->startAdvertising();
    Serial.println("📢 Restarting BLE advertising...");
    oldDeviceConnected = deviceConnected;
  }
  if (deviceConnected && !oldDeviceConnected) {
    oldDeviceConnected = deviceConnected;
    Serial.println("✅ Device connected, starting data stream");
  }
  
  // Read IMU
  readIMU();
  
  // Send BLE notification if connected
  if (deviceConnected && pCharacteristic != nullptr) {
    sendBLEData();
  }
  
  // 20Hz sampling rate (50ms per sample)
  delay(50);
}

// ============================================================================
// BLE Setup Function
// ============================================================================

void setupBLE() {
  // Create BLE device
  BLEDevice::init("LiftRight-Sensor");
  
  // Create BLE server
  pServer = BLEDevice::createServer();
  pServer->setCallbacks(new MyServerCallbacks());
  
  // Create BLE service
  BLEService *pService = pServer->createService(SERVICE_UUID);
  
  // Create BLE characteristic (with notify property)
  pCharacteristic = pService->createCharacteristic(
    CHARACTERISTIC_UUID,
    BLECharacteristic::PROPERTY_NOTIFY
  );
  
  // Add descriptor for notifications
  pCharacteristic->addDescriptor(new BLE2902());
  
  // Start service
  pService->start();
  
  // Start advertising
  BLEAdvertising *pAdvertising = BLEDevice::getAdvertising();
  pAdvertising->addServiceUUID(SERVICE_UUID);
  pAdvertising->setScanResponse(true);
  pAdvertising->setMinPreferred(0x06);
  pAdvertising->setMinPreferred(0x12);
  BLEDevice::startAdvertising();
  
  Serial.println("✅ BLE advertising started as 'LiftRight-Sensor'");
}

// ============================================================================
// Read IMU Sensors
// ============================================================================

void readIMU() {
  if (imu.readSensor() != 0) {
    Serial.println("⚠️ IMU read error");
    return;
  }
  
  // Get accelerometer data (m/s²)
  accelX = imu.getAccelX_mss();
  accelY = imu.getAccelY_mss();
  accelZ = imu.getAccelZ_mss();
  
  // Get gyroscope data (rad/s)
  gyroX = imu.getGyroX_rads();
  gyroY = imu.getGyroY_rads();
  gyroZ = imu.getGyroZ_rads();
  
  // Get magnetometer data (uT)
  magX = imu.getMagX_uT();
  magY = imu.getMagY_uT();
  magZ = imu.getMagZ_uT();
  
  // Get temperature (°C)
  temperature = imu.getTemperature_C();
  
  // Optional: Print to serial for debugging (comment out for production)
  static uint32_t lastPrint = 0;
  if (millis() - lastPrint > 1000) {
    lastPrint = millis();
    Serial.print("Accel(m/s²): ");
    Serial.print(accelX, 2); Serial.print(", ");
    Serial.print(accelY, 2); Serial.print(", ");
    Serial.print(accelZ, 2);
    Serial.print(" | Temp: ");
    Serial.print(temperature, 1);
    Serial.print("°C");
    if (deviceConnected) Serial.print(" | 📡 Streaming");
    Serial.println();
  }
}

// ============================================================================
// Send BLE Data (40 bytes total)
// ============================================================================

void sendBLEData() {
  // Allocate 40-byte buffer
  uint8_t data[40];
  int offset = 0;
  
  // Byte 0-3: Accel X (float32, little-endian)
  memcpy(&data[offset], &accelX, 4);
  offset += 4;
  
  // Byte 4-7: Accel Y
  memcpy(&data[offset], &accelY, 4);
  offset += 4;
  
  // Byte 8-11: Accel Z
  memcpy(&data[offset], &accelZ, 4);
  offset += 4;
  
  // Byte 12-15: Gyro X
  memcpy(&data[offset], &gyroX, 4);
  offset += 4;
  
  // Byte 16-19: Gyro Y
  memcpy(&data[offset], &gyroY, 4);
  offset += 4;
  
  // Byte 20-23: Gyro Z
  memcpy(&data[offset], &gyroZ, 4);
  offset += 4;
  
  // Byte 24-27: Mag X
  memcpy(&data[offset], &magX, 4);
  offset += 4;
  
  // Byte 28-31: Mag Y
  memcpy(&data[offset], &magY, 4);
  offset += 4;
  
  // Byte 32-35: Mag Z
  memcpy(&data[offset], &magZ, 4);
  offset += 4;
  
  // Byte 36-39: Temperature
  memcpy(&data[offset], &temperature, 4);
  
  // Send via BLE
  pCharacteristic->setValue(data, 40);
  pCharacteristic->notify();
}

// ============================================================================
// Optional: Alternative IMU Library (Adafruit MPU6050)
// ============================================================================

/*
// If using Adafruit MPU6050 instead:

#include <Adafruit_MPU6050.h>
#include <Adafruit_Sensor.h>

Adafruit_MPU6050 mpu;

void readIMU() {
  sensors_event_t a, g, temp;
  mpu.getEvent(&a, &g, &temp);
  
  accelX = a.acceleration.x;
  accelY = a.acceleration.y;
  accelZ = a.acceleration.z;
  
  gyroX = g.gyro.x;
  gyroY = g.gyro.y;
  gyroZ = g.gyro.z;
  
  temperature = temp.temperature;
}
*/

// ============================================================================
// Optional: Alternative BLE Characteristic UUID for Testing
// ============================================================================

/*
// If the characteristic UUID causes issues, try using a custom UUID:

#define CHARACTERISTIC_UUID "12345678-1234-5678-1234-567812345678"

// Or use a simpler approach:

BLECharacteristic *pCharacteristic = pService->createCharacteristic(
  "beb5483e-36e1-4688-b7f5-ea07361b26a8",
  BLECharacteristic::PROPERTY_NOTIFY
);
*/

```

## Hardware Wiring

### ESP32-C3 ↔ MPU9250 (I2C)

```
ESP32-C3 Pin | Signal | MPU9250 Pin
-------------|--------|------------
GPIO 5       | SCL    | SCL
GPIO 4       | SDA    | SDA
3.3V         | VCC    | VCC
GND          | GND    | GND
GPIO 2       | INT    | INT (optional)
```

### Alternative: MPU6050 (I2C Only)

```
ESP32-C3 Pin | Signal | MPU6050 Pin
-------------|--------|------------
GPIO 5       | SCL    | SCL
GPIO 4       | SDA    | SDA
3.3V         | VCC    | VCC
GND          | GND    | GND
```

## Installation Steps

1. **Install Arduino IDE**
   - Download from arduino.cc

2. **Add ESP32 Board Support**
   - Preferences → Additional Boards Manager URLs
   - Add: `https://raw.githubusercontent.com/espressif/arduino-esp32/gh-pages/package_esp32_index.json`
   - Boards Manager → Search "esp32" → Install latest version

3. **Install Required Libraries**
   - Sketch → Include Library → Manage Libraries
   - Search and install:
     - "BLE" (by Arduino)
     - "MPU9250" (by Hideaki Tai)
     - Optional: "Adafruit MPU6050"

4. **Configure Board Settings**
   - Tools → Board → ESP32 → ESP32-C3 Dev Module
   - Tools → Port → Select your COM port
   - Tools → Upload Speed → 115200

5. **Upload Sketch**
   - Copy the code above into Arduino IDE
   - Click Upload
   - Monitor serial output (Ctrl+Shift+M)

## Testing

### Via Serial Monitor
```
Output at 115200 baud shows:
- IMU readings every 1 second
- Connection status
- BLE status
```

### Via Flutter App
```
1. Open LiftRight app
2. Navigate to /sensor-monitoring
3. Tap Bluetooth FAB button
4. Select "LiftRight-Sensor" from list
5. View real-time data in dashboard
```

### Via BLE Scanner (Android)
```
1. Install "BLE Scanner" app
2. Find "LiftRight-Sensor"
3. Connect
4. Select characteristic 0x2A58
5. Enable notifications
6. View raw 40-byte data
```

## Sampling Rates & Performance

### 20Hz (50ms delay)
```
- Data points: 20 per second
- Bandwidth: ~800 bytes/sec
- BLE overhead: Very low
- Battery impact: Low
- ✅ Recommended
```

### 10Hz (100ms delay)
```
- Data points: 10 per second
- Bandwidth: ~400 bytes/sec
- Best for low power
- Less granular data
```

### 50Hz (20ms delay)
```
- Data points: 50 per second
- Bandwidth: ~2000 bytes/sec
- Higher battery drain
- More granular
- May cause BLE congestion
```

## Troubleshooting

### Issue: "Unknown board type" error
**Solution**: Ensure ESP32 board is installed (see Installation step 2)

### Issue: Upload fails with COM port error
**Solution**: 
- Check USB cable
- Reinstall CH340 driver (CP2102 for some ESP32 boards)
- Try different USB port

### Issue: IMU not responding
**Solution**:
- Verify I2C wiring
- Check MPU address (default 0x68, some boards 0x69)
- Use I2C scanner sketch to confirm address

### Issue: BLE not advertising
**Solution**:
- Check ESP32 power supply (needs stable 3.3V)
- Restart device
- Clear BLE cache on phone

### Issue: Data looks corrupted
**Solution**:
- Verify little-endian byte order in memcpy
- Check float packing is correct (4 bytes each)
- Use BLE Scanner to verify raw data

## Performance Optimization

```cpp
// Reduce serial printing in production
#define DEBUG 0  // Set to 1 for debugging

#if DEBUG
  Serial.println(...);
#endif
```

## Power Management

```cpp
// Low power mode (for battery-powered devices)
void enableLowPower() {
  // Reduce IMU sampling
  imu.setSampleRateDivider(9);  // Reduces rate by factor of 10
  
  // Increase BLE advertising interval
  // pAdvertising->setMinPreferred(0x20);
}
```

## Next: Flutter Integration

Once ESP32 is successfully streaming data:
1. Open Flutter app
2. Navigate to `/sensor-monitoring`
3. Scan for "LiftRight-Sensor"
4. Connect and view real-time data

All data is automatically parsed, buffered, and stored in SQLite!

## Support

- Check serial output for errors
- Monitor Bluetooth signal strength
- Verify database connectivity in Flutter
- Review SENSOR_INTEGRATION_GUIDE.md for full documentation
