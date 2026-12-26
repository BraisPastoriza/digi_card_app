import 'dart:ui';

/// Cardmarket's search for a card, by its printed number.
///
/// A search rather than the page of the art on screen: Cardmarket files each
/// printing under its own product name and version number (`V.2`, `V.3`, in
/// its own order), none of which the card data carries, so a link built for a
/// particular art would often lead nowhere. Searching the number lists every
/// printing with its picture, and the art is one tap from there.
///
/// The site is opened in the interface's language where Cardmarket has it,
/// Spanish for Galician, and in English otherwise.
Uri cardmarketSearchUri(String cardNumber, Locale locale) {
  final language = switch (locale.languageCode) {
    'es' || 'gl' => 'es',
    'de' || 'fr' || 'it' => locale.languageCode,
    _ => 'en',
  };
  return Uri.https('www.cardmarket.com', '/$language/Digimon/Products/Search', {
    'searchString': cardNumber,
  });
}
