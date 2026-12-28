import 'dart:async';

import 'account_auth.dart';

/// One event per change of the signed-in account (#673): a sign-in, a
/// sign-out or an account deletion.
///
/// [AccountAuth.accountChanges] fires on every auth event, including token
/// refreshes and (for gotrue) a replay of the current state to each new
/// listener. Those keep the same [AccountAuth.registeredEmail] and are
/// dropped. Errors on it (a failed token refresh) are not switches and are
/// dropped too. Each listener compares against the account at the time it
/// started listening.
Stream<void> accountSwitches(AccountAuth account) =>
    Stream<void>.multi((controller) {
      var last = account.registeredEmail;
      final subscription = account.accountChanges.listen(
        (_) {
          final current = account.registeredEmail;
          if (current == last) return;
          last = current;
          controller.add(null);
        },
        onError: (Object _) {},
        onDone: controller.close,
      );
      controller.onCancel = subscription.cancel;
    });
