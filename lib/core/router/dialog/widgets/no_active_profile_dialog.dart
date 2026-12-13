import 'package:hiddify/core/model/environment.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/utils/utils.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class NoActiveProfileDialog extends HookConsumerWidget {
  const NoActiveProfileDialog({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    return AlertDialog(
      title: Text(t.dialogs.noActiveProfile.title),
      content: Text(Environment.isSmartSplitWindows ? 'Добавь собственный профиль WireGuard из файла или буфера обмена, затем выбери его для подключения.' : t.dialogs.noActiveProfile.msg),
      actions: [
        if (!Environment.isSmartSplitWindows) TextButton(
          onPressed: () async {
            await UriUtils.tryLaunch(Uri.parse(t.dialogs.noActiveProfile.helpBtn.url));
          },
          child: Text(t.dialogs.noActiveProfile.helpBtn.label),
        ),
        TextButton(onPressed: () => context.pop(), child: Text(t.common.ok)),
      ],
    );
  }
}
