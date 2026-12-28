import 'black_hole.dart';
import '../player/player_controller.dart' show AccountLibrary;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:material_ui/material_ui.dart';

import 'welcome.dart';
import '../../core/firebase/flowly_firebase.dart';
import '../../core/data/api/flowly_api_service.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key, this.onAuthenticated});

  final VoidCallback? onAuthenticated;

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  static const _webId = String.fromEnvironment('FLOWLY_GOOGLE_WEB_CLIENT_ID');
  static Future<void>? _googleReady;

  bool _register = false;
  bool _emailMode = false;

  void _selectEmail(bool register) {
    setState(() {
      _emailMode = true;
      _register = register;
      _obscurePassword = true;
      _formKey.currentState?.reset();
      _error = null;
      _notice = null;
    });
  }

  void _backToWelcome() {
    if (_busy) return;
    _password.clear();
    setState(() {
      _emailMode = false;
      _error = null;
      _notice = null;
    });
  }

  bool _busy = false;
  bool _obscurePassword = true;
  String? _error;
  String? _notice;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  String _authError(FirebaseAuthException error) {
    switch (error.code) {
      case 'email-already-in-use':
        return 'Аккаунт с этой почтой уже существует.';
      case 'invalid-email':
        return 'Некорректный адрес электронной почты.';
      case 'weak-password':
        return 'Пароль слишком простой. Используйте не менее 8 символов.';
      case 'user-not-found':
      case 'wrong-password':
      case 'invalid-credential':
        return 'Неверная почта или пароль.';
      case 'too-many-requests':
        return 'Слишком много попыток. Попробуйте позже.';
      case 'network-request-failed':
        return 'Нет соединения. Проверьте интернет.';
      case 'operation-not-allowed':
        return 'В Firebase Console не включён вход по Email/Password.';
      default:
        return error.message ?? 'Не удалось выполнить запрос Firebase.';
    }
  }

  Future<void> _submit(FirebaseAuth auth) async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    final email = _email.text.trim();
    final password = _password.text;
    try {
      if (_register) {
        final credential = await auth.createUserWithEmailAndPassword(
          email: email,
          password: password,
        );
        final displayName = _name.text.trim();
        if (displayName.isNotEmpty) {
          try {
            await credential.user?.updateDisplayName(displayName);
          } on FirebaseAuthException {
            // The account was created even if the profile update failed.
          }
        }
        var notice = 'Аккаунт создан.';
        try {
          await credential.user?.sendEmailVerification();
          notice =
              'Аккаунт создан. Ссылка для подтверждения отправлена на почту.';
        } catch (_) {
          notice = 'Аккаунт создан. Подтверждение почты можно отправить позже.';
        }
        _notice = notice;
      } else {
        await auth.signInWithEmailAndPassword(email: email, password: password);
      }
      await _syncAccount();
      if (mounted) widget.onAuthenticated?.call();
    } on FirebaseAuthException catch (error) {
      _error = _authError(error);
    } catch (_) {
      _error = 'Не удалось связаться с Firebase. Попробуйте ещё раз.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _syncAccount() async {
    await AccountLibrary.instance.selectUser();
    if (!FlowLyApiService.instance.isConfigured) return;
    try {
      await FlowLyApiService.instance.connectAccount();
      _notice = '${_notice ?? ""} История синхронизирована с аккаунтом.'.trim();
    } catch (_) {
      _notice = 'Вход выполнен. Синхронизация пока недоступна.';
    }
  }

  Future<void> _googleLogin(FirebaseAuth auth) async {
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      final google = GoogleSignIn.instance;
      await (_googleReady ??= google.initialize(serverClientId: _webId));
      final account = await google.authenticate();
      final idToken = account.authentication.idToken;
      if (idToken == null || idToken.isEmpty) {
        _error = 'Google не подтвердил вход. Попробуйте ещё раз.';
        return;
      }
      await auth.signInWithCredential(
        GoogleAuthProvider.credential(idToken: idToken),
      );
      await _syncAccount();
      if (mounted) widget.onAuthenticated?.call();
    } on GoogleSignInException catch (error) {
      if (error.code == GoogleSignInExceptionCode.clientConfigurationError) {
        _error = 'Проверьте SHA-1 этого APK и настройки Google в Firebase.';
      } else if (error.code == GoogleSignInExceptionCode.canceled) {
        _error =
            'Вход не завершён. Если аккаунт уже выбран, проверьте SHA-1 подписи в Firebase.';
      } else {
        _error = 'Не удалось войти через Google. Попробуйте ещё раз.';
      }
    } on FirebaseAuthException catch (error) {
      _error = error.code == 'operation-not-allowed'
          ? 'Включите вход через Google в Firebase Authentication.'
          : 'Firebase не подтвердил вход через Google (${error.code}).';
    } catch (_) {
      _error = 'Не удалось подключиться к Google.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _signOut(FirebaseAuth auth) async {
    setState(() => _busy = true);
    try {
      await FlowLyApiService.instance.resetToAnonymous();
    } catch (_) {
      // Firebase sign-out must remain possible if the recommendation API is down.
    }
    try {
      await auth.signOut();
      await AccountLibrary.instance.selectUser();
      _emailMode = false;
      if (_webId.isNotEmpty) {
        try {
          final google = GoogleSignIn.instance;
          await (_googleReady ??= google.initialize(serverClientId: _webId));
          await google.signOut();
        } catch (_) {
          // Firebase is already signed out.
        }
      }
    } finally {
      if (mounted)
        setState(() {
          _busy = false;
          _notice = null;
          _error = null;
        });
    }
  }

  Future<void> _resetPassword(FirebaseAuth auth) async {
    final email = _email.text.trim();
    if (email.isEmpty || !email.contains('@')) {
      setState(() {
        _error = 'Сначала укажите корректную почту.';
        _notice = null;
      });
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      await auth.sendPasswordResetEmail(email: email);
      _notice = 'Письмо для сброса пароля отправлено.';
    } on FirebaseAuthException catch (error) {
      _error = _authError(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = FlowLyFirebase.auth;
    if (auth == null)
      return Scaffold(appBar: AppBar(), body: _buildFirebaseSetupNotice());
    if (widget.onAuthenticated != null) return _entry(auth);
    return StreamBuilder<User?>(
      stream: auth.authStateChanges(),
      initialData: auth.currentUser,
      builder: (context, snapshot) {
        final user = snapshot.data;
        if (user == null) return _entry(auth);
        return Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(title: const Text('Аккаунт FlowLy')),
          body: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: _buildSignedIn(user, auth),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _entry(FirebaseAuth auth) {
    if (!_emailMode)
      return Stack(
        children: [
          Welcome(
            busy: _busy,
            error: _error,
            onCreate: () => _selectEmail(true),
            onLogin: () => _selectEmail(false),
            onGoogle: () {
              if (_webId.isEmpty) {
                setState(
                  () => _error = 'Вход через Google недоступен в этой сборке.',
                );
                return;
              }
              _googleLogin(auth);
            },
          ),
          if (widget.onAuthenticated == null)
            _back(() => Navigator.of(context).pop()),
        ],
      );
    return PopScope<void>(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _backToWelcome();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Stack(
            children: [
              Positioned.fill(
                child: LayoutBuilder(
                  builder: (context, box) {
                    final width = box.maxWidth.clamp(0.0, 480.0);
                    final artHeight = (width * (_register ? .69 : .82)).clamp(
                      156.0,
                      box.maxHeight.clamp(156.0, 440.0),
                    );
                    return SingleChildScrollView(
                      key: ValueKey(_register),
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      child: Center(
                        child: SizedBox(
                          width: width,
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              minHeight: box.maxHeight,
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Column(
                                  children: [
                                    SizedBox(
                                      height: artHeight,
                                      width: width,
                                      child: const BlackHole(),
                                    ),
                                    Padding(
                                      padding: EdgeInsets.symmetric(
                                        horizontal: width * .065,
                                      ),
                                      child: _buildForm(auth),
                                    ),
                                  ],
                                ),
                                const Padding(
                                  padding: EdgeInsets.fromLTRB(10, 22, 10, 40),
                                  child: Text(
                                    'Рекомендации доступны и без аккаунта.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: Colors.white54,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              _back(_backToWelcome, safe: false),
            ],
          ),
        ),
      ),
    );
  }

  Widget _back(VoidCallback action, {bool safe = true}) => Positioned(
    left: 18,
    top: 12,
    child: SafeArea(
      top: safe,
      child: Material(
        color: const Color(0xff0a0a0a),
        shape: const CircleBorder(side: BorderSide(color: Colors.white24)),
        child: IconButton(
          tooltip: 'Назад',
          onPressed: _busy ? null : action,
          icon: const Icon(
            Icons.arrow_back_rounded,
            color: Colors.white,
            size: 21,
          ),
        ),
      ),
    ),
  );

  Widget _buildFirebaseSetupNotice() => const Center(
    child: Text(
      'В этой сборке Firebase недоступен. Можно слушать музыку без входа.',
      textAlign: TextAlign.center,
    ),
  );

  Widget _buildSignedIn(User user, FirebaseAuth auth) => Column(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      const CircleAvatar(
        radius: 34,
        backgroundColor: Color(0xFF24262B),
        child: Icon(Icons.person_rounded, size: 34, color: Colors.white),
      ),
      const SizedBox(height: 16),
      const Text(
        'Вы вошли в FlowLy',
        style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: 8),
      Text(
        user.displayName?.isNotEmpty == true
            ? user.displayName!
            : user.email ?? 'Пользователь',
        textAlign: TextAlign.center,
        style: const TextStyle(color: Color(0xFFB8BBC2)),
      ),
      if (_notice != null) ...[
        const SizedBox(height: 10),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            _notice!,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFFB8BBC2), fontSize: 12),
          ),
        ),
      ],
      if (user.email != null) ...[
        const SizedBox(height: 5),
        Text(
          user.emailVerified ? 'Почта подтверждена' : 'Почта не подтверждена',
          style: TextStyle(
            color: user.emailVerified ? Colors.white : const Color(0xFFB8BBC2),
            fontSize: 12,
          ),
        ),
      ],
      ValueListenableBuilder<String>(
        valueListenable: AccountLibrary.instance.status,
        builder: (_, status, __) => TextButton.icon(
          onPressed: () => AccountLibrary.instance.refresh(),
          icon: const Icon(Icons.sync_rounded),
          label: Text(
            status.isEmpty ? 'Синхронизировать' : status,
            textAlign: TextAlign.center,
          ),
        ),
      ),
      const SizedBox(height: 26),
      SizedBox(
        width: double.infinity,
        child: OutlinedButton(
          onPressed: _busy ? null : () => _signOut(auth),
          child: const Text('Выйти из аккаунта'),
        ),
      ),
    ],
  );

  Widget _buildForm(FirebaseAuth auth) => Form(
    key: _formKey,
    child: AutofillGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _register ? 'Создать аккаунт' : 'Войти в аккаунт',
            style: const TextStyle(
              fontSize: 29,
              fontWeight: FontWeight.w700,
              letterSpacing: -1,
              height: 1.15,
            ),
          ),
          const SizedBox(height: 9),
          const Text(
            'Синхронизируйте историю прослушивания между устройствами.',
            style: TextStyle(color: Colors.white60, fontSize: 14, height: 1.45),
          ),
          const SizedBox(height: 20),
          if (_register) ...[
            TextFormField(
              controller: _name,
              autofillHints: const [AutofillHints.name],
              textInputAction: TextInputAction.next,
              decoration: _decoration('Имя', Icons.person_outline_rounded),
            ),
            const SizedBox(height: 11),
          ],
          TextFormField(
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            textInputAction: TextInputAction.next,
            validator: (v) =>
                RegExp(r'^[^@\s]+@[^@\s]+$').hasMatch(v?.trim() ?? '')
                ? null
                : 'Введите корректную почту',
            decoration: _decoration(
              'Электронная почта',
              Icons.mail_outline_rounded,
            ),
          ),
          const SizedBox(height: 11),
          TextFormField(
            controller: _password,
            obscureText: _obscurePassword,
            autofillHints: [
              _register ? AutofillHints.newPassword : AutofillHints.password,
            ],
            onFieldSubmitted: (_) {
              if (!_busy) _submit(auth);
            },
            validator: (v) {
              final min = _register ? 8 : 6;
              return (v ?? '').length < min ? 'Минимум $min символов' : null;
            },
            decoration: _decoration('Пароль', Icons.lock_outline_rounded)
                .copyWith(
                  suffixIcon: IconButton(
                    tooltip: _obscurePassword
                        ? 'Показать пароль'
                        : 'Скрыть пароль',
                    onPressed: () =>
                        setState(() => _obscurePassword = !_obscurePassword),
                    icon: Icon(
                      _obscurePassword
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                      color: Colors.white60,
                    ),
                  ),
                ),
          ),
          if (!_register)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: Colors.white,
                  padding: EdgeInsets.zero,
                ),
                onPressed: _busy ? null : () => _resetPassword(auth),
                child: const Text('Забыли пароль?'),
              ),
            ),
          if (_error != null)
            Text(_error!, style: const TextStyle(color: Color(0xffff8787))),
          if (_notice != null)
            Text(_notice!, style: const TextStyle(color: Colors.white70)),
          SizedBox(height: _register ? 22 : 4),
          FilledButton(
            onPressed: _busy ? null : () => _submit(auth),
            style: FilledButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: Colors.black,
              minimumSize: const Size.fromHeight(53),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              textStyle: const TextStyle(
                fontFamily: 'Roboto',
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
            ),
            child: _busy
                ? const SizedBox.square(
                    dimension: 19,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.black,
                    ),
                  )
                : Text(_register ? 'Зарегистрироваться' : 'Войти'),
          ),
          const SizedBox(height: 5),
          TextButton(
            onPressed: _busy ? null : () => _selectEmail(!_register),
            child: Text.rich(
              TextSpan(
                text: _register ? 'Уже есть аккаунт? ' : 'Нет аккаунта? ',
                style: const TextStyle(
                  color: Colors.white60,
                  fontWeight: FontWeight.w400,
                ),
                children: [
                  TextSpan(
                    text: _register ? 'Войти' : 'Создать аккаунт',
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );

  InputDecoration _decoration(String label, IconData icon) {
    final outline = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: Colors.white24),
    );
    return InputDecoration(
      hintText: label,
      hintStyle: const TextStyle(color: Colors.white60, fontSize: 15),
      prefixIcon: Icon(icon, color: Colors.white60, size: 21),
      filled: true,
      fillColor: const Color(0xff101010),
      border: outline,
      enabledBorder: outline,
      focusedBorder: outline.copyWith(
        borderSide: const BorderSide(color: Colors.white70),
      ),
    );
  }
}
