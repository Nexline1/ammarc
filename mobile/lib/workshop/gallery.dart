// A check page for the Workshop parts: all 14 on engineering paper, turned together through the five views,
// with their ports shown as rings so the geometry and the connections can be checked by eye.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'iso.dart';
import 'parts.dart';

class PartsGallery extends StatefulWidget {
  const PartsGallery({super.key, this.arabic = false});
  final bool arabic;
  @override
  State<PartsGallery> createState() => _PartsGalleryState();
}

class _PartsGalleryState extends State<PartsGallery> {
  IsoView view = IsoView.frontRight;
  bool showPorts = true;
  final meshes = {for (final p in parts) p.id: p.build(p.defaultSize)};

  @override
  Widget build(BuildContext context) {
    final ar = widget.arabic;
    return Scaffold(
      backgroundColor: paper,
      appBar: AppBar(
        backgroundColor: paper,
        surfaceTintColor: paper,
        scrolledUnderElevation: 0,
        title: Text(ar ? 'قطع الورشة' : 'Workshop parts', style: TextStyle(fontWeight: FontWeight.w700, color: outlineInk)),
        actions: [
          IconButton(
            tooltip: ar ? 'نقاط الوصل' : 'Ports',
            onPressed: () => setState(() => showPorts = !showPorts),
            icon: Icon(showPorts ? Icons.radio_button_checked : Icons.radio_button_unchecked, color: outlineInk),
          ),
        ],
      ),
      body: Column(children: [
        Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Row(children: [
            Expanded(child: Text(ar ? view.labelAr : view.label, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: outlineInk))),
            FilledButton.icon(
              onPressed: () {
                HapticFeedback.selectionClick();
                setState(() => view = view.next);
              },
              style: FilledButton.styleFrom(backgroundColor: outlineInk, foregroundColor: paper, shape: StadiumBorder()),
              icon: Icon(Icons.threesixty_rounded, size: 18),
              label: Text(ar ? 'لف' : 'Turn'),
            ),
          ]),
        ),
        Expanded(
          child: GridView.builder(
            padding: EdgeInsets.fromLTRB(12, 0, 12, 24),
            gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 220, mainAxisSpacing: 10, crossAxisSpacing: 10, childAspectRatio: 0.82),
            itemCount: parts.length,
            itemBuilder: (context, i) {
              final p = parts[i];
              return Container(
                decoration: BoxDecoration(color: paper, borderRadius: BorderRadius.circular(16), border: Border.all(color: paperGrid, width: 1.5)),
                child: Column(children: [
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.all(10),
                      child: CustomPaint(size: Size.infinite, painter: PartPainter(meshes[p.id]!, view, ports: showPorts ? p.ports(p.defaultSize) : [])),
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.fromLTRB(8, 0, 8, 10),
                    child: Column(children: [
                      Text(ar ? p.ar : p.en, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5, color: outlineInk)),
                      SizedBox(height: 2),
                      Text(p.label(p.defaultSize), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: outlineInk.withValues(alpha: 0.6))),
                    ]),
                  ),
                ]),
              );
            },
          ),
        ),
      ]),
    );
  }
}

/// Draws one part fitted into its box, with optional port rings.
/// Each part's picture for tiles and previews, built once: rebuilding ~50 meshes on every tap made the shelf stutter,
/// and a new mesh each build also made every tile repaint.
final _thumbs = <String, Mesh>{};
Mesh thumbMesh(PartDef p, [String? size]) => _thumbs.putIfAbsent('${p.id}|${size ?? p.defaultSize}', () => p.build(size ?? p.defaultSize));

class PartPainter extends CustomPainter {
  PartPainter(this.mesh, this.view, {this.ports = const []});
  final Mesh mesh;
  final IsoView view;
  final List<Port> ports;

  @override
  void paint(Canvas canvas, Size size) {
    final cam = Camera(view);
    final b = mesh.projectedBounds(cam);
    final k = math.min(size.width / b.width, size.height / b.height) * 0.86;
    final origin = Offset(size.width / 2, size.height / 2) - b.center * k;
    canvas.clipRect(Offset.zero & size); // the shadow stays inside its tile
    mesh.paint(canvas, cam, origin: origin, scale: k);
    for (final p in ports) {
      final c = origin + cam.project(p.pos) * k;
      final tip = origin + cam.project(p.pos + p.facing * (14 / k).clamp(6.0, 40.0)) * k;
      final ring = Paint()
        ..color = portIdle
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2;
      canvas.drawLine(c, tip, ring..strokeWidth = 1.5);
      canvas.drawCircle(c, 5.5, Paint()..color = Colors.white);
      canvas.drawCircle(c, 5.5, ring..strokeWidth = 2);
    }
  }

  @override
  bool shouldRepaint(PartPainter old) => old.view != view || old.mesh != mesh || old.ports.length != ports.length;
}
