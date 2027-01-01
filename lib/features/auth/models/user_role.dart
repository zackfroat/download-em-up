/// Supported account roles for InsideTeam
enum UserRole {
  staff,
  admin,

  /// Verifies expense claims. No admin rights.
  finance,

  /// Staff who also verify stub settings on their assigned projects.
  supervisor;

  String get displayName {
    switch (this) {
      case UserRole.staff:
        return 'Staff';
      case UserRole.admin:
        return 'Admin';
      case UserRole.finance:
        return 'Finance';
      case UserRole.supervisor:
        return 'Supervisor';
    }
  }

  bool get isAdmin => this == UserRole.admin;
  bool get isStaff => this == UserRole.staff;
  bool get isFinance => this == UserRole.finance;

  static UserRole fromString(String? roleStr) {
    if (roleStr == null) return UserRole.staff;
    final normalized = roleStr.trim().toLowerCase();
    if (normalized == 'admin') return UserRole.admin;
    if (normalized == 'finance') return UserRole.finance;
    if (normalized == 'supervisor') return UserRole.supervisor;
    return UserRole.staff;
  }
}
