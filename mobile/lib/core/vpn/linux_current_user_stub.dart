/// Non-Linux stub: there is no uid to pass and no helper to install.
int Function()? linuxCurrentUserUidOverride;

/// Always 0 off Linux; tests use [linuxCurrentUserUidOverride].
int linuxCurrentUserUid() {
  final override = linuxCurrentUserUidOverride;
  if (override != null) return override();
  return 0;
}
