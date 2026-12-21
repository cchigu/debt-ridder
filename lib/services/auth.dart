import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

/// Signing in with Google. Everything in the app is tied to the signed-in
/// account.
class Auth extends ChangeNotifier {
  Auth({FirebaseAuth? auth}) : _auth = auth ?? FirebaseAuth.instance;

  final FirebaseAuth _auth;
  bool _googleReady = false;
  bool _busy = false;

  Stream<User?> get userChanges => _auth.authStateChanges();
  User? get user => _auth.currentUser;

  /// Signing in or out right now.
  bool get busy => _busy;

  /// Shows Google's account picker. Returns an error to show, or null if
  /// signed in (or cancelled).
  Future<String?> signIn() async {
    _setBusy(true);
    try {
      final google = GoogleSignIn.instance;
      if (!_googleReady) {
        await google.initialize();
        _googleReady = true;
      }
      final account = await google.authenticate();
      final idToken = account.authentication.idToken;
      if (idToken == null) return 'Google didn\'t return a sign-in token. Try again.';
      await _auth.signInWithCredential(GoogleAuthProvider.credential(idToken: idToken));
      return null;
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) return null;
      return 'Couldn\'t sign in with Google (${e.code.name}'
          '${e.description == null ? '' : ': ${e.description}'})';
    } on FirebaseAuthException catch (e) {
      return 'Couldn\'t sign in (${e.code})';
    } catch (e) {
      return 'Couldn\'t sign in: $e';
    } finally {
      _setBusy(false);
    }
  }

  Future<void> signOut() async {
    _setBusy(true);
    try {
      await _auth.signOut();
      try {
        await GoogleSignIn.instance.signOut();
      } catch (_) {
        // Not initialized this session; nothing to sign out of.
      }
    } finally {
      _setBusy(false);
    }
  }

  void _setBusy(bool value) {
    _busy = value;
    notifyListeners();
  }
}
