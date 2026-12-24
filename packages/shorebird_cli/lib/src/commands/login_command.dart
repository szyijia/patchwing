import 'dart:convert';
import 'dart:io';

import 'package:mason_logger/mason_logger.dart';
import 'package:shorebird_cli/src/auth/auth.dart';
import 'package:shorebird_cli/src/json_output.dart';
import 'package:shorebird_cli/src/logging/logging.dart';
import 'package:shorebird_cli/src/shorebird_command.dart';

/// {@template login_command}
/// `pw login`
/// Login as a new Shorebird user.
/// {@endtemplate}
class LoginCommand extends ShorebirdCommand {
  /// {@macro login_command}
  LoginCommand({Future<String> Function()? readTokenFromStdin})
    : _readTokenFromStdin =
          readTokenFromStdin ?? (() => stdin.transform(utf8.decoder).join()) {
    argParser
      ..addOption(
        'token',
        help:
            'Authenticate non-interactively with a Patchwing API key '
            '(pw_api_...) and save it locally.',
      )
      ..addFlag(
        'token-stdin',
        negatable: false,
        help:
            'Read a Patchwing API key (pw_api_...) from stdin and save it '
            'locally (recommended for scripts and AI agents).',
      )
      ..addFlag(
        'force',
        abbr: 'f',
        negatable: false,
        help: 'Overwrite existing saved credentials when using --token.',
      );
  }

  final Future<String> Function() _readTokenFromStdin;

  @override
  String get description => 'Login as a new Patchwing user.';

  @override
  String get name => 'login';

  @override
  Future<int> run() async {
    final parsedResults = resultsOrNull;
    final tokenArg = parsedResults?['token'] as String?;
    final tokenFromStdin = parsedResults?['token-stdin'] == true;
    final force = parsedResults?['force'] == true;

    if (tokenArg != null && tokenFromStdin) {
      const message = 'Cannot specify both --token and --token-stdin.';
      if (isJsonMode) {
        emitJsonError(code: JsonErrorCode.usageError, message: message);
      } else {
        logger.err(message);
      }
      return ExitCode.usage.code;
    }

    if (tokenArg != null || tokenFromStdin) {
      return _loginWithToken(
        tokenArg: tokenArg,
        tokenFromStdin: tokenFromStdin,
        force: force,
      );
    }

    if (auth.isAuthenticated) {
      final emailDisplay = auth.email;
      if (isJsonMode) {
        emitJsonSuccess({
          'already_logged_in': true,
          'email': emailDisplay,
          'credentials_path': auth.credentialsFilePath,
        });
        return ExitCode.success.code;
      }
      logger
        ..info(
          emailDisplay != null
              ? 'You are already logged in as <$emailDisplay>.'
              : 'You are already authenticated via API key.',
        )
        ..info(
          'Run ${lightCyan.wrap('pw logout')} to log out and try again.',
        );
      return ExitCode.success.code;
    }

    if (isJsonMode) {
      emitJsonError(
        code: JsonErrorCode.interactivePromptRequired,
        message: 'Interactive browser login is not available in --json mode.',
        hint: 'Pass --token <pw_api_...> or --token-stdin.',
      );
      return ExitCode.usage.code;
    }

    try {
      await auth.login(prompt: prompt);
    } on UserNotFoundException catch (error) {
      final consoleUri = Uri.https('console.patchwing.net');
      logger
        ..err('''
We could not find a Patchwing account for ${error.email}.''')
        ..info(
          """If you have not yet created an account, you can do so at "${link(uri: consoleUri)}". If you believe this is an error, please reach out to us via Discord, we're happy to help!""",
        );
      return ExitCode.software.code;
    } on Exception catch (error) {
      logger.err(error.toString());
      return ExitCode.software.code;
    }

    logger.info('''

🎉 ${lightGreen.wrap('Welcome to Patchwing! You are now logged in as <${auth.email}>.')}

🔑 Credentials are stored in ${lightCyan.wrap(auth.credentialsFilePath)}.
🚪 To logout use: "${lightCyan.wrap('pw logout')}".''');
    return ExitCode.success.code;
  }

  Future<int> _loginWithToken({
    required String? tokenArg,
    required bool tokenFromStdin,
    required bool force,
  }) async {
    if (auth.isAuthenticated && !force) {
      final emailDisplay = auth.email;
      if (isJsonMode) {
        emitJsonSuccess({
          'already_logged_in': true,
          'email': emailDisplay,
          'credentials_path': auth.credentialsFilePath,
        });
        return ExitCode.success.code;
      }
      logger
        ..info(
          emailDisplay != null
              ? 'You are already logged in as <$emailDisplay>.'
              : 'You are already authenticated via API key.',
        )
        ..info(
          'Run ${lightCyan.wrap('pw logout')} or pass '
          '${lightCyan.wrap('--force')} to replace saved credentials.',
        );
      return ExitCode.success.code;
    }

    final rawToken = tokenFromStdin
        ? (await _readTokenFromStdin()).trim()
        : tokenArg!.trim();
    if (rawToken.isEmpty) {
      const message = 'API key cannot be empty.';
      if (isJsonMode) {
        emitJsonError(code: JsonErrorCode.usageError, message: message);
      } else {
        logger.err(message);
      }
      return ExitCode.usage.code;
    }

    try {
      await auth.loginWithApiKey(apiKey: rawToken, force: force);
    } on FormatException catch (error) {
      if (isJsonMode) {
        emitJsonError(code: JsonErrorCode.usageError, message: error.message);
      } else {
        logger.err(error.message);
      }
      return ExitCode.usage.code;
    } on Exception catch (error) {
      if (isJsonMode) {
        emitJsonError(
          code: JsonErrorCode.softwareError,
          message: error.toString(),
        );
      } else {
        logger.err(error.toString());
      }
      return ExitCode.software.code;
    }

    if (isJsonMode) {
      emitJsonSuccess({
        'email': auth.email,
        'auth_type': 'api_key',
        'credentials_path': auth.credentialsFilePath,
      });
      return ExitCode.success.code;
    }

    logger.info('''

🎉 ${lightGreen.wrap('Welcome to Patchwing! You are now logged in as <${auth.email}>.')}

🔑 API key credentials are stored in ${lightCyan.wrap(auth.credentialsFilePath)}.
🚪 To logout use: "${lightCyan.wrap('pw logout')}".''');
    return ExitCode.success.code;
  }

  /// Prompt the user to log in.
  void prompt(String url) {
    logger.info('''
The Patchwing CLI needs your authorization to manage apps, releases, and patches on your behalf.

In a browser, visit this URL to log in:

${styleBold.wrap(styleUnderlined.wrap(lightCyan.wrap(url)))}

Waiting for your authorization...''');
  }
}
