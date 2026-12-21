import 'package:material_ui/material_ui.dart';

/// Shared by settings routes so the rule stays fixed while the body scrolls.
class SettingsDivider extends StatelessWidget implements PreferredSizeWidget {
  const SettingsDivider({super.key});
  @override
  Size get preferredSize => const Size.fromHeight(1);
  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 480),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: MediaQuery.sizeOf(context).width < 350 ? 14 : 24,
        ),
        child: const Divider(height: 1),
      ),
    ),
  );
}
