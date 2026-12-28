import 'package:wakelock_plus/wakelock_plus.dart';

/// Abstraction for keeping the device awake while a transfer is active.
abstract class TransferWakelockService {
  /// Acquires the screen/CPU wakelock.
  Future<void> acquire();

  /// Releases the screen/CPU wakelock.
  Future<void> release();
}

/// [TransferWakelockService] backed by `wakelock_plus`.
class WakelockPlusService implements TransferWakelockService {
  bool _isHeld = false;

  @override
  Future<void> acquire() async {
    if (_isHeld) return;
    _isHeld = true;
    try {
      await WakelockPlus.enable();
    } catch (_) {
      // Safely ignore in headless test or unsupported environments.
    }
  }

  @override
  Future<void> release() async {
    if (!_isHeld) return;
    _isHeld = false;
    try {
      await WakelockPlus.disable();
    } catch (_) {
      // Safely ignore in headless test or unsupported environments.
    }
  }
}

