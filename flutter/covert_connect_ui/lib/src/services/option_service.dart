import 'package:covert_connect/src/services/app_storage.dart';

class OptionService {
  static const _keyShowTotalTransfer = "showTotalTransfer";

  bool _showTotalTransfer = true;

  bool get showTotalTransfer => _showTotalTransfer;

  OptionService() {
    _showTotalTransfer = AppStorage.prefs.read<bool>(_keyShowTotalTransfer) ?? _showTotalTransfer;
  }

  Future<void> setShowTotalTransfer(bool value) async {
    _showTotalTransfer = value;
    await AppStorage.prefs.write(_keyShowTotalTransfer, _showTotalTransfer);
  }
}
