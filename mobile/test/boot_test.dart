// A server error or no signal while opening must never look like being signed out.
import 'package:ammarc/state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized(); // every request in a test answers with status 400
  test('opening with a failing server keeps trying and says so, without showing the sign-in page', () async {
    SharedPreferences.setMockInitialValues({});
    AppState.i.boot();
    await Future.delayed(const Duration(milliseconds: 2600));
    expect(AppState.i.authed, isNull);
    expect(AppState.i.stuck, isTrue);
  });
}
