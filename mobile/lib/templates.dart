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
  Template('Eid Mubarak', 0xFFFFD54F, 64, 0.6,
      {'nastaliq': true, 'shadow': true, 'textAnim': 'fade', 'effect': 'warm'}),
  Template('Jumma Mubarak', 0xFF69F0AE, 60, 0.6,
      {'nastaliq': true, 'shadow': true, 'fade': true, 'effect': 'soft'}),
  Template('Salgirah', 0xFFFF5252, 64, 0.7,
      {'shadow': true, 'textAnim': 'slide', 'effect': 'vivid', 'zoomTo': 1.15}),
  Template('Sale Offer', 0xFFFFD54F, 72, 0.7,
      {'ratio': 9 / 16, 'shadow': true, 'textAnim': 'slide', 'effect': 'vivid'}),
  Template('Food Review', 0xFFFFFFFF, 48, -0.7,
      {'shadow': true, 'effect': 'warm', 'saturation': 25.0}),
  Template('Travel', 0xFF40C4FF, 60, 0.0,
      {'shadow': true, 'textAnim': 'fade', 'effect': 'cinema', 'zoomTo': 1.2}),
  Template('Cinematic', 0xFFFFFFFF, 40, -0.8,
      {'ratio': 16 / 9, 'effect': 'cinema', 'fade': true, 'contrast': 0.1}),
  Template('Sad Status', 0xFFFFFFFF, 48, 0.0,
      {'nastaliq': true, 'effect': 'noir', 'fade': true, 'zoomTo': 1.2}),
  Template('Retro', 0xFFFFD54F, 52, -0.6,
      {'effect': 'vintage', 'shadow': true, 'fade': true}),
  Template('News', 0xFFFFFFFF, 44, -0.8,
      {'shadow': true, 'textAnim': 'slide', 'contrast': 0.1}),
  Template('Purani Film', 0xFFFFFFFF, 44, -0.7,
      {'gray': true, 'contrast': 0.15, 'fade': true}),
];

/// Photo template: kitni pictures, aur un par kaun sa design lage.
class PhotoTemplate {
  const PhotoTemplate(this.count, this.text, this.style);
  final int count;
  final String text;
  final Template style;
}

const photoTemplates = [
  PhotoTemplate(4, 'عید مبارک', Template('Eid', 0xFFFFD54F, 64, 0.6,
      {'ratio': 9 / 16, 'nastaliq': true, 'shadow': true, 'textAnim': 'fade', 'effect': 'warm', 'fade': true})),
  PhotoTemplate(5, 'سالگرہ مبارک', Template('Salgirah', 0xFFFF5252, 64, 0.7,
      {'ratio': 9 / 16, 'nastaliq': true, 'shadow': true, 'textAnim': 'slide', 'effect': 'vivid', 'fade': true})),
  PhotoTemplate(6, 'شادی مبارک', Template('Shadi', 0xFFFFD54F, 60, -0.7,
      {'ratio': 9 / 16, 'nastaliq': true, 'shadow': true, 'textAnim': 'fade', 'effect': 'soft', 'fade': true})),
  PhotoTemplate(4, 'خاص آفر', Template('Shop Sale', 0xFFFFD54F, 72, 0.7,
      {'ratio': 9 / 16, 'nastaliq': true, 'shadow': true, 'textAnim': 'slide', 'effect': 'vivid'})),
  PhotoTemplate(5, 'خوبصورت یادیں', Template('Yaadein', 0xFFFFFFFF, 56, -0.7,
      {'ratio': 9 / 16, 'nastaliq': true, 'shadow': true, 'textAnim': 'fade', 'effect': 'sepia', 'fade': true})),
];

const stickerEmojis = [
  '😀', '😂', '🤣', '😍', '🥰', '😎', '🤩', '😭', '😡', '😱', '🤔', '🙏', '👍', '👎', '👏', '💪', '👉', '👇', '❤️', '💔', '💯', '🔥', '⭐', '✨', '🎉', '🎂', '🎁', '🏆', '🌙', '☀️', '🌈', '🌹', '🌸', '⚡', '💥', '🎵', '📢', '✅', '❌', '❓', '❗', '💰', '🛒', '📍', '📞', '🕌', '🇵🇰', '🏏',
];
