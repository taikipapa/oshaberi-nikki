import 'package:material_ui/material_ui.dart';

/// Text whose line breaks are chosen by hand. When the phone is small or its
/// text size is large the letters shrink instead of breaking a line.
class FitText extends StatelessWidget {
  const FitText(this.data, {super.key, this.style, this.textAlign});
  final String data;
  final TextStyle? style;
  final TextAlign? textAlign;
  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    alignment: textAlign == TextAlign.center
        ? Alignment.center
        : AlignmentDirectional.centerStart,
    child: Text(data, style: style, textAlign: textAlign),
  );
}
