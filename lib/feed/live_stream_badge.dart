import 'package:material_ui/material_ui.dart';

import '../ui/app_theme_data.dart';

class LiveStreamBadge extends StatelessWidget {
  const LiveStreamBadge({super.key, required this.label, this.compact = false});

  final String label;
  final bool compact;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          color: Colors.redAccent.withValues(alpha: .88),
          borderRadius: BorderRadius.circular(appCapsuleRadius),
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(
              horizontal: compact ? 6 : 8, vertical: compact ? 2 : 3),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (!compact) ...[
              const Icon(Icons.circle, size: 7, color: Colors.white),
              const SizedBox(width: 4),
            ],
            Flexible(
                child: Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: compact ? 10 : 11,
                        fontWeight: FontWeight.w700))),
          ]),
        ),
      );
}
