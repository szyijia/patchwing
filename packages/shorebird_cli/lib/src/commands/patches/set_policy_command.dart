import 'package:mason_logger/mason_logger.dart';
import 'package:shorebird_cli/src/code_push_client_wrapper.dart';
import 'package:shorebird_cli/src/common_arguments.dart';
import 'package:shorebird_cli/src/json_output.dart';
import 'package:shorebird_cli/src/logging/logging.dart';
import 'package:shorebird_cli/src/shorebird_command.dart';
import 'package:shorebird_cli/src/third_party/flutter_tools/lib/src/base/process.dart';
import 'package:shorebird_code_push_client/shorebird_code_push_client.dart';

/// {@template set_policy_command}
/// `pw patches set-policy`
/// Updates the client restart policy (`silent` | `prompt` | `force`) and/or
/// notes for an existing patch.
/// {@endtemplate}
class SetPolicyCommand extends ShorebirdCommand {
  /// {@macro set_policy_command}
  SetPolicyCommand() {
    argParser
      ..addOption(
        CommonArguments.releaseVersionArg.name,
        help: CommonArguments.patchReleaseVersionDescription,
        mandatory: true,
      )
      ..addOption(
        'patch-number',
        help: 'The patch number to update (e.g. 1).',
        mandatory: true,
      )
      ..addOption(
        'mode',
        help: 'Restart policy: silent, prompt, or force.',
        allowed: ['silent', 'prompt', 'force'],
      )
      ..addOption(
        'notes',
        help: 'Optional update notes shown to users in prompt/force dialogs.',
      )
      ..addOption(
        CommonArguments.appIdArg.name,
        help: CommonArguments.appIdArg.description,
      )
      ..addOption(
        CommonArguments.flavorArg.name,
        help: 'The product flavor to target.',
      );
  }

  @override
  String get name => 'set-policy';

  @override
  String get description =>
      'Set the client restart policy (silent, prompt, force) and/or notes '
      'for an existing patch.\n\n'
      '${ShorebirdCommand.jsonHint('pw patches set-policy --release-version 1.0.9+16 --patch-number 1 --mode prompt --notes "修复字幕同步" --json')}';

  @override
  Future<int> run() async {
    final (:appId, :errorCode) = await resolveAppId();
    if (errorCode != null) return errorCode;

    final releaseVersion =
        results[CommonArguments.releaseVersionArg.name] as String;
    final rawPatchNumber = results['patch-number'] as String;
    final patchNumber = int.tryParse(rawPatchNumber);
    if (patchNumber == null || patchNumber < 1) {
      const msg = 'Invalid --patch-number. Expected a positive integer.';
      if (isJsonMode) {
        emitJsonError(code: JsonErrorCode.usageError, message: msg);
      } else {
        logger.err(msg);
      }
      return ExitCode.usage.code;
    }

    final mode = results['mode'] as String?;
    final notes = results['notes'] as String?;
    if (mode == null && notes == null) {
      const msg = 'At least one of --mode or --notes must be provided.';
      if (isJsonMode) {
        emitJsonError(code: JsonErrorCode.usageError, message: msg);
      } else {
        logger.err(msg);
      }
      return ExitCode.usage.code;
    }

    final Release release;
    final List<ReleasePatch> patches;
    try {
      release = await codePushClientWrapper.getRelease(
        appId: appId,
        releaseVersion: releaseVersion,
      );
      patches = await codePushClientWrapper.getReleasePatches(
        appId: appId,
        releaseId: release.id,
      );
    } on ProcessExit catch (e) {
      if (isJsonMode) {
        emitJsonError(
          code: JsonErrorCode.fetchFailed,
          message: 'Failed to fetch patches for release "$releaseVersion".',
        );
        return e.exitCode;
      }
      rethrow;
    }

    final target = patches.where((p) => p.number == patchNumber).firstOrNull;
    if (target == null) {
      final msg =
          'Patch #$patchNumber not found for release "$releaseVersion".';
      if (isJsonMode) {
        emitJsonError(code: JsonErrorCode.fetchFailed, message: msg);
      } else {
        logger.err(msg);
      }
      return ExitCode.software.code;
    }

    try {
      final updated = await codePushClientWrapper.updatePatchPolicy(
        appId: appId,
        patchId: target.id,
        updateMode: mode,
        notes: notes,
      );
      if (isJsonMode) {
        emitJsonSuccess({'patch': updated});
        return ExitCode.success.code;
      }
      logger.success(
        'Updated Patch #$patchNumber policy '
        '(mode=${updated['update_mode']}, notes=${updated['notes'] ?? '-'}).',
      );
      return ExitCode.success.code;
    } on ProcessExit catch (e) {
      if (isJsonMode) {
        emitJsonError(
          code: JsonErrorCode.fetchFailed,
          message: 'Failed to update patch policy.',
        );
        return e.exitCode;
      }
      rethrow;
    }
  }
}
