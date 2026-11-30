/// 作ったパスキー（[secret] は作るときに秘密の値を返さない端末では null）
typedef BioCredential = ({String id, bool enabled, List<int>? secret});

Future<bool> biometricAvailable() async => false;

Future<BioCredential> biometricRegister(List<int> salt) =>
    throw UnsupportedError('biometric');

Future<List<int>?> biometricSecret(String id, List<int> salt) async => null;
