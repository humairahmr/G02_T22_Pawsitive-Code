import 'package:flutter/material.dart';

/// Local selections from Blackboxstudio Bintulu's Instagram and Facebook posts.
enum StudioPhoto {
  couple(-0.45),
  flowers(0),
  party(-0.2),
  speaker(-0.55),
  portrait(-0.1),
  rom(-0.1),
  preWedding(-0.45),
  convocation(-0.12),
  wedding(-0.04),
  event(-0.08),
  engagement(-0.25),
  guests(-0.1),
  ceremony(0.22),
  rings(0.22),
  convo(0.4),
  graduate(-0.45),
  maternity(0.05);

  const StudioPhoto(this.focus);
  final double focus;

  Widget image(IconData fallback, {bool full = false}) => Image.asset(
    'assets/image/studio_$name.jpg',
    fit: full ? BoxFit.contain : BoxFit.cover,
    cacheWidth: full ? null : 900,
    alignment: Alignment(0, focus),
    excludeFromSemantics: true,
    errorBuilder: (_, _, _) =>
        Center(child: Icon(fallback, color: Colors.white38, size: 48)),
  );
}

class StudioPhotoBackground extends StatelessWidget {
  const StudioPhotoBackground(
    this.photo,
    this.icon, {
    super.key,
    this.banner = false,
  });
  final StudioPhoto photo;
  final IconData icon;
  final bool banner;

  @override
  Widget build(BuildContext context) => Positioned.fill(
    child: ClipRRect(
      borderRadius: BorderRadius.circular(banner ? 18 : 16),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (banner)
            LayoutBuilder(
              builder: (_, constraints) {
                final strip = switch (photo) {
                  StudioPhoto.convocation => [
                    StudioPhoto.graduate,
                    photo,
                    StudioPhoto.convo,
                  ],
                  StudioPhoto.guests => [
                    StudioPhoto.speaker,
                    photo,
                    StudioPhoto.ceremony,
                  ],
                  _ => [StudioPhoto.preWedding, photo, StudioPhoto.engagement],
                };
                if (constraints.maxWidth < constraints.maxHeight * 3) {
                  return photo.image(icon);
                }
                if (constraints.maxWidth > constraints.maxHeight * 7) {
                  strip.insert(1, StudioPhoto.couple);
                  strip.insert(3, StudioPhoto.rings);
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final item in strip) Expanded(child: item.image(icon)),
                  ],
                );
              },
            )
          else
            photo.image(icon),
          if (!banner)
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.transparent,
                    Color(0x14000000),
                    Color(0xCE000000),
                  ],
                  stops: [0, 0.42, 1],
                ),
              ),
            ),
        ],
      ),
    ),
  );
}
