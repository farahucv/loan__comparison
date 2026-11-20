import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/app_settings.dart';
import 'home_screen.dart';

class AdminDashboardScreen extends StatefulWidget {
  final String adminName;

  const AdminDashboardScreen({
    super.key,
    required this.adminName,
  });

  @override
  State<AdminDashboardScreen> createState() =>
      _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends State<AdminDashboardScreen> {
  final SupabaseClient supabase = Supabase.instance.client;

  bool isLoading = true;
  bool isAdmin = false;
  bool isRefreshing = false;
  String? errorMessage;
  String selectedStatus = 'pending';
  String? processingUserId;

  List<Map<String, dynamic>> pendingLenders = [];
  List<Map<String, dynamic>> approvedLenders = [];
  List<Map<String, dynamic>> rejectedLenders = [];

  String tr(String value) => AppSettings.instance.tr(value);

  List<Map<String, dynamic>> get visibleLenders {
    switch (selectedStatus) {
      case 'approved':
        return approvedLenders;
      case 'rejected':
        return rejectedLenders;
      default:
        return pendingLenders;
    }
  }

  @override
  void initState() {
    super.initState();
    _initialize();
  }

  Future<void> _initialize() async {
    try {
      final result = await supabase.rpc('is_rushd_admin');

      if (result != true) {
        throw Exception('Administrator access denied.');
      }

      if (!mounted) return;
      setState(() {
        isAdmin = true;
        errorMessage = null;
      });

      await loadLenders(showLoader: true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        isAdmin = false;
        errorMessage = e.toString();
        isLoading = false;
      });
    }
  }

  Future<List<Map<String, dynamic>>> _fetchLenders(
    String status,
  ) async {
    final result = await supabase.rpc(
      'admin_get_lenders_by_status',
      params: {'p_status': status},
    );

    return (result as List)
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  Future<void> loadLenders({bool showLoader = false}) async {
    if (showLoader && mounted) {
      setState(() {
        isLoading = true;
        errorMessage = null;
      });
    } else if (mounted) {
      setState(() {
        isRefreshing = true;
        errorMessage = null;
      });
    }

    try {
      final results = await Future.wait([
        _fetchLenders('pending'),
        _fetchLenders('approved'),
        _fetchLenders('rejected'),
      ]);

      if (!mounted) return;
      setState(() {
        pendingLenders = results[0];
        approvedLenders = results[1];
        rejectedLenders = results[2];
        isLoading = false;
        isRefreshing = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        errorMessage = e.toString();
        isLoading = false;
        isRefreshing = false;
      });
    }
  }

  Future<void> updateLender({
    required Map<String, dynamic> lender,
    required String action,
    String? rejectionReason,
  }) async {
    final userId = lender['id']?.toString();
    if (userId == null || userId.isEmpty) return;

    setState(() => processingUserId = userId);

    try {
      await supabase.rpc(
        'admin_review_lender',
        params: {
          'p_user_id': userId,
          'p_action': action,
          'p_reason': rejectionReason,
        },
      );

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            action == 'approve'
                ? tr('Lender approved successfully')
                : tr('Lender rejected successfully'),
          ),
          backgroundColor: action == 'approve'
              ? Colors.green.shade700
              : Colors.red.shade700,
        ),
      );

      await loadLenders();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString()),
          backgroundColor: Colors.redAccent,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => processingUserId = null);
      }
    }
  }

  Future<void> _confirmApprove(
    Map<String, dynamic> lender,
  ) async {
    final name = lender['full_name']?.toString() ?? '-';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(tr('Approve Lender')),
        content: Text(
          '${tr('Are you sure you want to approve')} $name?',
        ),
        actions: [
          TextButton(
            onPressed: () =>
                Navigator.pop(dialogContext, false),
            child: Text(tr('Cancel')),
          ),
          ElevatedButton(
            onPressed: () =>
                Navigator.pop(dialogContext, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xff00A8E8),
              foregroundColor: Colors.white,
            ),
            child: Text(tr('Approve')),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await updateLender(
        lender: lender,
        action: 'approve',
      );
    }
  }

  Future<void> _showRejectDialog(
    Map<String, dynamic> lender,
  ) async {
    final controller = TextEditingController();
    final formKey = GlobalKey<FormState>();
    final name = lender['full_name']?.toString() ?? '-';

    final reason = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: Text(tr('Reject Lender')),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${tr('You are rejecting')} $name.'),
              const SizedBox(height: 16),
              Text(
                tr('Rejection Reason'),
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              TextFormField(
                controller: controller,
                autofocus: true,
                minLines: 3,
                maxLines: 5,
                decoration: InputDecoration(
                  hintText: tr(
                    'Write the reason for rejection...',
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  alignLabelWithHint: true,
                ),
                validator: (value) {
                  if (value == null || value.trim().isEmpty) {
                    return tr(
                      'Please enter a rejection reason.',
                    );
                  }
                  if (value.trim().length < 5) {
                    return tr(
                      'Please enter at least 5 characters.',
                    );
                  }
                  return null;
                },
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(tr('Cancel')),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.redAccent,
              foregroundColor: Colors.white,
            ),
            onPressed: () {
              if (formKey.currentState!.validate()) {
                Navigator.pop(
                  dialogContext,
                  controller.text.trim(),
                );
              }
            },
            child: Text(tr('Confirm Reject')),
          ),
        ],
      ),
    );

    controller.dispose();

    if (reason != null && reason.trim().isNotEmpty) {
      await updateLender(
        lender: lender,
        action: 'reject',
        rejectionReason: reason.trim(),
      );
    }
  }

  Future<void> signOut() async {
    try {
      await supabase.auth.signOut();

      if (!mounted) return;

      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(
          builder: (_) => const HomeScreen(),
        ),
        (route) => false,
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${tr('Error signing out:')} $e',
          ),
          backgroundColor: Colors.redAccent,
        ),
      );
    }
  }

  void _selectStatus(String status) {
    setState(() => selectedStatus = status);
  }

  @override
  Widget build(BuildContext context) {
    final settings = AppSettings.instance;

    return AnimatedBuilder(
      animation: settings,
      builder: (context, _) => Scaffold(
        body: Container(
          width: double.infinity,
          height: double.infinity,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                AppPalette.bg1,
                AppPalette.bg2,
                AppPalette.bg3,
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
          child: SafeArea(
            child: isLoading
                ? const Center(
                    child: CircularProgressIndicator(),
                  )
                : !isAdmin
                    ? _errorView()
                    : _dashboard(),
          ),
        ),
      ),
    );
  }

  Widget _dashboard() {
    return Column(
      children: [
        _topBar(),
        Expanded(
          child: RefreshIndicator(
            onRefresh: loadLenders,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final isMobile = constraints.maxWidth < 900;

                return ListView(
                  padding: EdgeInsets.symmetric(
                    horizontal: isMobile ? 16 : 40,
                    vertical: 24,
                  ),
                  children: [
                    if (isMobile) ...[
                      _welcomePanel(),
                      const SizedBox(height: 20),
                      _quickStats(),
                    ] else
                      Row(
                        crossAxisAlignment:
                            CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            flex: 5,
                            child: _welcomePanel(),
                          ),
                          const SizedBox(width: 24),
                          Expanded(
                            flex: 6,
                            child: _quickStats(),
                          ),
                        ],
                      ),
                    const SizedBox(height: 28),
                    _sectionHeader(),
                    const SizedBox(height: 16),
                    _statusSelector(),
                    const SizedBox(height: 18),
                    if (errorMessage != null)
                      _inlineError()
                    else if (visibleLenders.isEmpty)
                      _emptyState()
                    else
                      ...visibleLenders.map(_lenderCard),
                    if (isRefreshing) ...[
                      const SizedBox(height: 12),
                      const Center(
                        child: CircularProgressIndicator(),
                      ),
                    ],
                  ],
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _topBar() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 820;

        return Padding(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 16 : 40,
            vertical: compact ? 12 : 20,
          ),
          child: Row(
            children: [
              Image.asset(
                'assets/images/rushd_log.png',
                width: compact ? 110 : 180,
                errorBuilder: (context, error, stackTrace) =>
                    const Text(
                  'Rushd',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const Spacer(),
              
              TextButton.icon(
                onPressed: signOut,
                icon: const Icon(
                  Icons.logout,
                  color: Colors.white70,
                ),
                label: Text(
                  tr('Sign Out'),
                  style: const TextStyle(
                    color: Colors.white70,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _welcomePanel() {
    return Container(
      padding: const EdgeInsets.all(30),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(25),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 6,
            ),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.admin_panel_settings_outlined,
                  color: Colors.white60,
                  size: 15,
                ),
                const SizedBox(width: 7),
                Text(
                  tr('Rushd Administration'),
                  style: const TextStyle(
                    color: Colors.white60,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 25),
          Text(
            '${AppSettings.instance.isArabic ? 'أهلًا' : 'Welcome'}, ${widget.adminName.isNotEmpty ? widget.adminName : 'Administrator'}',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 32,
              fontWeight: FontWeight.bold,
              height: 1.2,
            ),
          ),
          const SizedBox(height: 14),
          Text(
            tr(
              'Manage lender registrations and verification requests.',
            ),
            style: const TextStyle(
              color: Colors.white70,
              fontSize: 14,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 28),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.verified_user_outlined,
                  color: Colors.lightBlue,
                  size: 28,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment:
                        CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr('Verification Center'),
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        tr(
                          'Review and manage lender account status.',
                        ),
                        style: const TextStyle(
                          color: Colors.white60,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _quickStats() {
    return Column(
      children: [
        Row(
          children: [
            _statCard(
              tr('Pending Verification'),
              pendingLenders.length.toString(),
              Icons.pending_actions,
              const Color(0xffffb74d),
            ),
            const SizedBox(width: 12),
            _statCard(
              tr('Verified Lenders'),
              approvedLenders.length.toString(),
              Icons.verified_outlined,
              const Color(0xff65d6a5),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            _statCard(
              tr('Rejected Accounts'),
              rejectedLenders.length.toString(),
              Icons.cancel_outlined,
              const Color(0xffff8585),
            ),
            const SizedBox(width: 12),
            _statCard(
              tr('Total Lenders'),
              (
                pendingLenders.length +
                approvedLenders.length +
                rejectedLenders.length
              ).toString(),
              Icons.groups_outlined,
              Colors.lightBlueAccent,
            ),
          ],
        ),
      ],
    );
  }

  Widget _statCard(
    String label,
    String value,
    IconData icon,
    Color accent,
  ) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 18,
        ),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.07),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.08),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: accent, size: 23),
            const SizedBox(height: 14),
            Text(
              value,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 25,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 5),
            Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white60,
                fontSize: 11,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _actionCard({
    required String title,
    required String description,
    required IconData icon,
    required VoidCallback onTap,
    bool isFullWidth = false,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        width: isFullWidth ? double.infinity : null,
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.07),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.08),
          ),
        ),
        child: Row(
          children: [
            Icon(icon, color: Colors.lightBlue, size: 27),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment:
                    CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    description,
                    style: const TextStyle(
                      color: Colors.white60,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(
              Icons.arrow_forward_ios,
              color: Colors.white54,
              size: 14,
            ),
          ],
        ),
      ),
    );
  }

  Widget _sectionHeader() {
    return Row(
      children: [
        Expanded(
          child: Text(
            tr('Lender Account Management'),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 23,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        IconButton(
          tooltip: tr('Refresh'),
          onPressed:
              isRefreshing ? null : () => loadLenders(),
          icon: const Icon(
            Icons.refresh,
            color: Colors.lightBlue,
          ),
        ),
      ],
    );
  }

  Widget _statusSelector() {
    return Container(
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          _statusTab(
            'pending',
            tr('Pending'),
            pendingLenders.length,
          ),
          _statusTab(
            'approved',
            tr('Verified'),
            approvedLenders.length,
          ),
          _statusTab(
            'rejected',
            tr('Rejected'),
            rejectedLenders.length,
          ),
        ],
      ),
    );
  }

  Widget _statusTab(
    String status,
    String label,
    int count,
  ) {
    final selected = selectedStatus == status;

    final color = status == 'pending'
        ? const Color(0xffffb74d)
        : status == 'approved'
            ? const Color(0xff65d6a5)
            : const Color(0xffff8585);

    return Expanded(
      child: InkWell(
        onTap: () => _selectStatus(status),
        borderRadius: BorderRadius.circular(12),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(
            vertical: 12,
            horizontal: 5,
          ),
          decoration: BoxDecoration(
            color: selected
                ? Colors.white.withValues(alpha: 0.12)
                : null,
            borderRadius: BorderRadius.circular(12),
            border: selected
                ? Border.all(
                    color: color.withValues(alpha: 0.6),
                  )
                : null,
          ),
          child: Column(
            children: [
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: selected
                      ? Colors.white
                      : Colors.white60,
                  fontSize: 12,
                  fontWeight: selected
                      ? FontWeight.bold
                      : FontWeight.normal,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                count.toString(),
                style: TextStyle(
                  color: color,
                  fontWeight: FontWeight.bold,
                  fontSize: 17,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _lenderCard(Map<String, dynamic> lender) {
    final name = lender['full_name']?.toString() ?? '-';
    final bank = lender['bank_name']?.toString() ?? '-';
    final phone = lender['phone']?.toString() ?? '-';
    final createdAt = _formatDate(lender['created_at']);
    final reason =
        lender['lender_rejection_reason']?.toString();
    final userId = lender['id']?.toString();
    final busy =
        userId != null && processingUserId == userId;

    final status =
        lender['lender_verification_status']?.toString() ??
            selectedStatus;

    final statusColor = status == 'approved'
        ? const Color(0xff65d6a5)
        : status == 'rejected'
            ? const Color(0xffff8585)
            : const Color(0xffffb74d);

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.10),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.lightBlue.withValues(alpha: 0.13),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(
                  Icons.account_balance_outlined,
                  color: Colors.lightBlue,
                ),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Text(
                  name,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  tr(
                    status == 'approved'
                        ? 'Verified'
                        : status == 'rejected'
                            ? 'Rejected'
                            : 'Pending',
                  ),
                  style: TextStyle(
                    color: statusColor,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          _detail(
            Icons.business_outlined,
            tr('Represented Bank'),
            bank,
          ),
          const SizedBox(height: 10),
          _detail(
            Icons.phone_outlined,
            tr('Phone'),
            phone,
          ),
          const SizedBox(height: 10),
          _detail(
            Icons.calendar_today_outlined,
            tr('Registration Date'),
            createdAt,
          ),
          if (status == 'rejected' &&
              reason != null &&
              reason.trim().isNotEmpty) ...[
            const SizedBox(height: 16),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.redAccent.withValues(alpha: 0.09),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                crossAxisAlignment:
                    CrossAxisAlignment.start,
                children: [
                  Text(
                    tr('Rejection Reason'),
                    style: const TextStyle(
                      color: Color(0xffffaaaa),
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    reason,
                    style: const TextStyle(
                      color: Colors.white70,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (status == 'pending') ...[
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: busy
                        ? null
                        : () => _showRejectDialog(lender),
                    icon: const Icon(Icons.close),
                    label: Text(tr('Reject')),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.redAccent,
                      side: const BorderSide(
                        color: Colors.redAccent,
                      ),
                      padding: const EdgeInsets.symmetric(
                        vertical: 13,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: busy
                        ? null
                        : () => _confirmApprove(lender),
                    icon: const Icon(Icons.check),
                    label: Text(tr('Approve')),
                    style: ElevatedButton.styleFrom(
                      backgroundColor:
                          const Color(0xff00A8E8),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        vertical: 13,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            if (busy) ...[
              const SizedBox(height: 12),
              const LinearProgressIndicator(),
            ],
          ],
        ],
      ),
    );
  }

  Widget _detail(
    IconData icon,
    String label,
    String value,
  ) {
    return Row(
      children: [
        Icon(
          icon,
          color: Colors.lightBlue,
          size: 19,
        ),
        const SizedBox(width: 10),
        Text(
          label,
          style: const TextStyle(
            color: Colors.white70,
          ),
        ),
        const SizedBox(width: 4),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(
              color: Colors.white,
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }

  Widget _emptyState() {
    final message = selectedStatus == 'pending'
        ? 'No pending lender accounts'
        : selectedStatus == 'approved'
            ? 'No verified lender accounts'
            : 'No rejected lender accounts';

    return Container(
      padding: const EdgeInsets.all(35),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        children: [
          const Icon(
            Icons.verified_outlined,
            color: Colors.lightBlue,
            size: 50,
          ),
          const SizedBox(height: 14),
          Text(
            tr(message),
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 17,
            ),
          ),
        ],
      ),
    );
  }

  Widget _inlineError() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.redAccent.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.error_outline,
            color: Colors.redAccent,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              errorMessage ??
                  tr('Unable to load lender accounts.'),
              style: const TextStyle(
                color: Colors.white,
              ),
            ),
          ),
          IconButton(
            onPressed: () =>
                loadLenders(showLoader: true),
            icon: const Icon(
              Icons.refresh,
              color: Colors.white,
            ),
          ),
        ],
      ),
    );
  }

  Widget _errorView() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.lock_outline,
              color: Colors.redAccent,
              size: 55,
            ),
            const SizedBox(height: 16),
            Text(
              tr('Administrator access denied'),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              errorMessage ?? '',
              style: const TextStyle(
                color: Colors.white70,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            ElevatedButton(
              onPressed: signOut,
              child: Text(tr('Sign Out')),
            ),
          ],
        ),
      ),
    );
  }

  Widget _navItem(
    String title, {
    bool active = false,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          tr(title),
          style: TextStyle(
            color: active
                ? Colors.lightBlue
                : Colors.white60,
            fontSize: 14,
            fontWeight: active
                ? FontWeight.bold
                : FontWeight.normal,
          ),
        ),
        if (active) ...[
          const SizedBox(height: 4),
          Container(
            width: 25,
            height: 2,
            color: Colors.lightBlue,
          ),
        ],
      ],
    );
  }

  String _formatDate(dynamic value) {
    if (value == null) return '-';

    final parsed = DateTime.tryParse(value.toString());
    if (parsed == null) return value.toString();

    final local = parsed.toLocal();
    final day = local.day.toString().padLeft(2, '0');
    final month = local.month.toString().padLeft(2, '0');

    return '$day/$month/${local.year}';
  }
}