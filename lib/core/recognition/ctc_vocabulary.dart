import 'dart:convert';

class CtcVocabulary {
  CtcVocabulary._(this._idToToken, this.blankId, this._sentencePiece);

  final Map<int, String> _idToToken;
  final int blankId;
  final bool _sentencePiece;
  int get size =>
      blankId + 1 > _idToToken.length ? blankId + 1 : _idToToken.length;

  factory CtcVocabulary.fromJson(String source) {
    final values = jsonDecode(source) as Map<String, dynamic>;
    if (values['format'] == 'sentencepiece') {
      final tokens = (values['tokens'] as List<dynamic>).cast<String>();
      final blank = values['blank_id'];
      if (blank is! int || blank != tokens.length) {
        throw const FormatException(
          'SentencePiece CTC blank must follow the token list.',
        );
      }
      return CtcVocabulary._(
        Map.unmodifiable({
          for (var index = 0; index < tokens.length; index++)
            index: tokens[index]
        }),
        blank,
        true,
      );
    }
    final idToToken = <int, String>{};
    for (final entry in values.entries) {
      idToToken[entry.value as int] = entry.key;
    }
    final blank = values['<pad>'];
    if (blank is! int) {
      throw const FormatException('CTC vocabulary has no <pad> blank token.');
    }
    return CtcVocabulary._(Map.unmodifiable(idToToken), blank, false);
  }

  String decodeCtc(Iterable<int> tokenIds) {
    final output = StringBuffer();
    int? previous;
    for (final id in tokenIds) {
      if (id != previous && id != blankId) {
        final token = _idToToken[id];
        if (token != null && token != '<unk>') {
          if (_sentencePiece) {
            if (!token.startsWith('<')) output.write(token);
          } else {
            output.write(token == '|' ? ' ' : token);
          }
        }
      }
      previous = id;
    }
    final decoded = _sentencePiece
        ? output.toString().replaceAll('▁', ' ')
        : output.toString();
    return decoded.trim().replaceAll(RegExp(r'\s+'), ' ');
  }
}
