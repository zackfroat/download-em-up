import 'package:flutter/material.dart';
import '../../../core/constants/colors.dart';

/// Modal dialog illustrating the full Stub Setting & Approved Drawing Flowchart
class StubFlowchartModal extends StatelessWidget {
  const StubFlowchartModal({super.key});

  @override
  Widget build(BuildContext context) {
    final isMobile = MediaQuery.of(context).size.width < 600;

    return Dialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      insetPadding: EdgeInsets.symmetric(
        horizontal: isMobile ? 10 : 20,
        vertical: isMobile ? 12 : 24,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 780, maxHeight: 840),
        child: Column(
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 20, 16),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppColors.brand.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.account_tree_rounded,
                      color: AppColors.brand,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Approved Drawing & Stub Setting Protocol',
                          style: TextStyle(
                            fontSize: 16.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.darkText,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'From the approved drawing to the final approval',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: AppColors.borderLight),

            // Scrollable Flowchart canvas
            Expanded(
              child: SingleChildScrollView(
                padding:
                    const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 620),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        _buildStartPill('START'),
                        _buildArrowDown(),
                        _buildProcessBox(
                          title: 'Send and Approve the Drawing',
                          subtitle: 'Staff send it; an admin approves it, sets the access code and enters its A1, A2 and B1 table',
                        ),
                        _buildArrowDown(),
                        _buildProcessBox(
                          title: 'Open the Approved Drawing',
                          subtitle: 'Staff enter the access code in the job',
                        ),
                        _buildArrowDown(),
                        _buildProcessBox(
                          title: 'Download the Drawing',
                          subtitle: 'Keep it on the device for use at site',
                        ),
                        _buildArrowDown(),
                        _buildProcessBox(
                          title: 'Find the Stub Setting in the Drawing',
                          subtitle: 'A1, A2 and B1 for the tower height',
                        ),
                        _buildArrowDown(),
                        _buildProcessBox(
                          title: 'Set the Theodolite and Enter the Values',
                          subtitle: 'The app compares them with the drawing table',
                        ),
                        _buildArrowDown(),
                        _buildProcessBox(
                          title: 'Supervisor Verifies the Setting',
                          subtitle: 'Never the person who entered it',
                        ),
                        _buildArrowDown(),
                        _buildDecisionCard(
                          question: 'Setting Verified?',
                          yesLabel: 'Proceed with concreting and record it',
                          noLabel: 'Correct the theodolite and enter the values again',
                        ),
                        _buildArrowDown(),
                        _buildProcessBox(
                          title: 'Record the Final Inspection',
                          subtitle: 'Measured plumbness against the project limit; a fail must be inspected again',
                        ),
                        _buildArrowDown(),
                        _buildProcessBox(
                          title: 'Upload the Verification Records',
                          subtitle: 'Photos or PDF',
                        ),
                        _buildArrowDown(),
                        _buildProcessBox(
                          title: 'Submit for Final Approval',
                          subtitle: 'An admin approves it or sends it back',
                        ),
                        _buildArrowDown(),
                        _buildStartPill('COMPLETED', isEnd: true),
                        const SizedBox(height: 20),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStartPill(String label, {bool isEnd = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 7),
      decoration: BoxDecoration(
        color: isEnd ? AppColors.successGreen : AppColors.brand,
        borderRadius: BorderRadius.circular(20),
        boxShadow: const [
          BoxShadow(
            color: Color(0x10000000),
            blurRadius: 6,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Text(
        label,
        style: const TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w800,
          color: Colors.white,
          letterSpacing: 1.2,
        ),
      ),
    );
  }

  Widget _buildArrowDown() {
    return Column(
      children: [
        Container(
          width: 2,
          height: 16,
          color: AppColors.borderLight,
        ),
        const Icon(Icons.arrow_drop_down, size: 18, color: AppColors.textSubtle),
      ],
    );
  }

  Widget _buildProcessBox({
    required String title,
    required String subtitle,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.borderLight),
        boxShadow: const [
          BoxShadow(
            color: Color(0x06000000),
            blurRadius: 6,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        children: [
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: AppColors.darkText,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 11,
              color: AppColors.textMuted,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDecisionCard({
    required String question,
    required String yesLabel,
    required String noLabel,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFBEB),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFFDE68A), width: 1.5),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.help_outline_rounded,
                  color: Color(0xFFD97706), size: 18),
              const SizedBox(width: 6),
              Text(
                question,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF92400E),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final isNarrow = constraints.maxWidth < 460;

              final yesWidget = Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.borderLight),
                ),
                child: Column(
                  children: [
                    const Text(
                      '✓ YES',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: AppColors.successGreen,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      yesLabel,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.darkText,
                      ),
                    ),
                  ],
                ),
              );

              final noWidget = Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.borderLight),
                ),
                child: Column(
                  children: [
                    const Text(
                      '✕ NO',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFFDC2626),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      noLabel,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.darkText,
                      ),
                    ),
                  ],
                ),
              );

              if (isNarrow) {
                return Column(
                  children: [
                    yesWidget,
                    const SizedBox(height: 8),
                    noWidget,
                  ],
                );
              }

              return Row(
                children: [
                  Expanded(child: yesWidget),
                  const SizedBox(width: 10),
                  Expanded(child: noWidget),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

