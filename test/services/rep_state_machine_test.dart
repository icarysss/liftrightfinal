import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_liftright/services/rep_state_machine.dart';
import 'package:flutter_application_liftright/services/exercise_rep_thresholds.dart';

void main() {
  // Ascending-style thresholds (bicep curl): extension low, flexion high,
  // span = 105deg.
  const thresholds = RepThresholds(extensionAngle: 10, flexionAngle: 115);

  group('RepStateMachine - full rep', () {
    test('a full excursion (>=70% ROM) that returns to atRest increments fullRepCount and reports full', () {
      final machine = RepStateMachine(thresholds: thresholds);
      RepCompletion? completion;

      // Leave REST: sustained past 18% of span (~18.9deg) for >=140ms.
      completion = machine.addSample(jointAngle: 10, restBaseline: 10, atRest: true, tsMs: 0);
      expect(completion, isNull);
      expect(machine.phase, RepMachinePhase.rest);

      completion = machine.addSample(jointAngle: 40, restBaseline: 10, atRest: false, tsMs: 50);
      expect(completion, isNull); // over threshold but not yet debounced
      expect(machine.phase, RepMachinePhase.rest);

      completion = machine.addSample(jointAngle: 42, restBaseline: 10, atRest: false, tsMs: 200);
      expect(completion, isNull);
      expect(machine.phase, RepMachinePhase.moving); // debounce satisfied (200-50 >= 140ms)
      expect(machine.currentRepNumber, 1);

      // Reach >=70% of span (115 - 0.70*105 = ~83.5) -> PEAK.
      completion = machine.addSample(jointAngle: 100, restBaseline: 10, atRest: false, tsMs: 800);
      expect(completion, isNull);
      expect(machine.phase, RepMachinePhase.peak);

      // Return to REST (atRest=true AND back under restReturnFrac).
      completion = machine.addSample(jointAngle: 11, restBaseline: 10, atRest: true, tsMs: 1600);
      expect(completion, isNotNull);
      expect(completion!.type, RepType.full);
      expect(completion.repNumber, 1);
      expect(machine.fullRepCount, 1);
      expect(machine.phase, RepMachinePhase.rest);
    });
  });

  group('RepStateMachine - partial rep', () {
    test('an excursion that never reaches 70% ROM completes as partial, not counted as full', () {
      final machine = RepStateMachine(thresholds: thresholds);

      machine.addSample(jointAngle: 10, restBaseline: 10, atRest: true, tsMs: 0);
      machine.addSample(jointAngle: 40, restBaseline: 10, atRest: false, tsMs: 50);
      machine.addSample(jointAngle: 42, restBaseline: 10, atRest: false, tsMs: 200); // -> moving, rep 1
      // Only reaches ~48% of span (10 + 0.48*105 = ~60) - well under the 70% peak bar.
      machine.addSample(jointAngle: 60, restBaseline: 10, atRest: false, tsMs: 500);
      final completion =
          machine.addSample(jointAngle: 11, restBaseline: 10, atRest: true, tsMs: 1000);

      expect(completion, isNotNull);
      expect(completion!.type, RepType.partial);
      expect(completion.repNumber, 1);
      expect(machine.fullRepCount, 0); // NOT counted as a real rep
    });
  });

  group('RepStateMachine - debounce rejects a single noisy sample', () {
    test('a lone over-threshold sample that reverts before the debounce window elapses never leaves REST', () {
      final machine = RepStateMachine(thresholds: thresholds);

      machine.addSample(jointAngle: 10, restBaseline: 10, atRest: true, tsMs: 0);
      // Single noisy spike well past moveEnterFrac...
      machine.addSample(jointAngle: 50, restBaseline: 10, atRest: false, tsMs: 50);
      expect(machine.phase, RepMachinePhase.rest); // not yet - still within debounce window
      // ...but it immediately reverts back under threshold before 140ms elapses.
      machine.addSample(jointAngle: 12, restBaseline: 10, atRest: true, tsMs: 90);
      expect(machine.phase, RepMachinePhase.rest);
      expect(machine.currentRepNumber, 0); // no rep was ever started
    });
  });

  group('RepStateMachine - return to REST requires the atRest flag, not just a raw angle window', () {
    test('a low relative angle alone does not complete the rep while atRest is false', () {
      final machine = RepStateMachine(thresholds: thresholds);
      machine.addSample(jointAngle: 10, restBaseline: 10, atRest: true, tsMs: 0);
      machine.addSample(jointAngle: 40, restBaseline: 10, atRest: false, tsMs: 50);
      machine.addSample(jointAngle: 42, restBaseline: 10, atRest: false, tsMs: 200); // moving
      machine.addSample(jointAngle: 100, restBaseline: 10, atRest: false, tsMs: 800); // peak

      // Angle has swung back down into the "rest window" but atRest is still
      // false (e.g. still under muscle tension) - must NOT complete the rep.
      final stillLoaded =
          machine.addSample(jointAngle: 11, restBaseline: 10, atRest: false, tsMs: 1600);
      expect(stillLoaded, isNull);
      expect(machine.phase, isNot(RepMachinePhase.rest));

      final completion =
          machine.addSample(jointAngle: 11, restBaseline: 10, atRest: true, tsMs: 1700);
      expect(completion, isNotNull);
      expect(completion!.type, RepType.full);
    });
  });

  group('RepStateMachine - rep_phase label', () {
    test('reports resting/concentric/eccentric across a full excursion', () {
      final machine = RepStateMachine(thresholds: thresholds);
      expect(machine.phaseLabel, RepPhaseLabel.resting);

      machine.addSample(jointAngle: 10, restBaseline: 10, atRest: true, tsMs: 0);
      machine.addSample(jointAngle: 40, restBaseline: 10, atRest: false, tsMs: 50);
      machine.addSample(jointAngle: 42, restBaseline: 10, atRest: false, tsMs: 200);
      expect(machine.phaseLabel, RepPhaseLabel.concentric);

      machine.addSample(jointAngle: 100, restBaseline: 10, atRest: false, tsMs: 800); // peak
      expect(machine.phaseLabel, RepPhaseLabel.concentric);

      machine.addSample(jointAngle: 70, restBaseline: 10, atRest: false, tsMs: 1000); // descending
      expect(machine.phaseLabel, RepPhaseLabel.eccentric);

      machine.addSample(jointAngle: 11, restBaseline: 10, atRest: true, tsMs: 1600); // rest
      expect(machine.phaseLabel, RepPhaseLabel.resting);
    });
  });

  group('RepStateMachine.reset', () {
    test('clears phase, counts and the flexion-direction lock', () {
      final machine = RepStateMachine(thresholds: thresholds);
      machine.addSample(jointAngle: 10, restBaseline: 10, atRest: true, tsMs: 0);
      machine.addSample(jointAngle: 40, restBaseline: 10, atRest: false, tsMs: 50);
      machine.addSample(jointAngle: 42, restBaseline: 10, atRest: false, tsMs: 200);
      machine.addSample(jointAngle: 100, restBaseline: 10, atRest: false, tsMs: 800);
      machine.addSample(jointAngle: 11, restBaseline: 10, atRest: true, tsMs: 1600);
      expect(machine.fullRepCount, 1);

      machine.reset();

      expect(machine.fullRepCount, 0);
      expect(machine.currentRepNumber, 0);
      expect(machine.phase, RepMachinePhase.rest);
    });
  });
}
