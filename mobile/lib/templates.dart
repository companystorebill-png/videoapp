/// Tayar designs: text ka andaz aur video ke options ek saath.
class Template {
  const Template(this.name, this.color, this.size, this.pos, this.fx);
  final String name;
  final int color;
  final double size, pos;
  final Map<String, Object> fx;
}

/// Template lagane se pehle ye options saada kiye jate hain.
const Map<String, Object> plainStyle = {
  'ratio': 0.0, 'effect': 'none', 'nastaliq': false, 'shadow': false,
  'textAnim': 'none', 'fade': false, 'zoomFrom': 1.0, 'zoomTo': 1.0,
  'gray': false, 'contrast': 0.0, 'saturation': 0.0, 'bright': 0.0, 'textX': 0.0,
};

const templates = [
  Template('Urdu Quote', 0xFFFFD54F, 56, 0.0,
      {'nastaliq': true, 'shadow': true, 'textAnim': 'fade', 'fade': true}),
  Template('Shayari', 0xFFFFFFFF, 52, -0.5,
      {'nastaliq': true, 'shadow': true, 'textAnim': 'slide', 'effect': 'sepia', 'zoomTo': 1.2}),
  Template('WhatsApp Status', 0xFFFFFFFF, 48, -0.7,
      {'ratio': 9 / 16, 'shadow': true, 'fade': true, 'saturation': 15.0}),
  Template('Vlog Title', 0xFF40C4FF, 72, 0.7,
      {'shadow': true, 'textAnim': 'slide', 'contrast': 0.1, 'saturation': 20.0}),
  Template('Purani Film', 0xFFFFFFFF, 44, -0.7,
      {'gray': true, 'contrast': 0.15, 'fade': true}),
];
