class FactCheckSourceModel {
  final String publisher;
  final String url;
  final String? publisherSite;
  final String? title;
  final String? rating;
  final String? reviewDate;
  final String? matchedClaim;
  final bool exactMatch;

  const FactCheckSourceModel({
    required this.publisher,
    required this.url,
    required this.exactMatch,
    this.publisherSite,
    this.title,
    this.rating,
    this.reviewDate,
    this.matchedClaim,
  });

  factory FactCheckSourceModel.fromJson(Map<String, dynamic> json) =>
      FactCheckSourceModel(
        publisher: json['publisher'] as String? ?? 'Unknown publisher',
        publisherSite: json['publisher_site'] as String?,
        url: json['url'] as String? ?? '',
        title: json['title'] as String?,
        rating: json['rating'] as String?,
        reviewDate: json['review_date'] as String?,
        matchedClaim: json['matched_claim'] as String?,
        exactMatch: json['exact_match'] as bool? ?? false,
      );
}

class FactCheckClaimModel {
  final String id;
  final String text;
  final String verdict;
  final String explanation;
  final List<FactCheckSourceModel> sources;

  const FactCheckClaimModel({
    required this.id,
    required this.text,
    required this.verdict,
    required this.explanation,
    required this.sources,
  });

  factory FactCheckClaimModel.fromJson(Map<String, dynamic> json) =>
      FactCheckClaimModel(
        id: json['id'] as String? ?? '',
        text: json['text'] as String? ?? '',
        verdict: json['verdict'] as String? ?? 'unverified',
        explanation: json['explanation'] as String? ?? '',
        sources: (json['sources'] as List? ?? const [])
            .whereType<Map>()
            .map((item) => FactCheckSourceModel.fromJson(
                  Map<String, dynamic>.from(item),
                ))
            .toList(),
      );
}

class FactCheckReportModel {
  final String id;
  final String verdict;
  final String provider;
  final String extractionMethod;
  final String extractionNote;
  final String submittedText;
  final bool candidatesTruncated;
  final List<FactCheckClaimModel> claims;

  const FactCheckReportModel({
    required this.id,
    required this.verdict,
    required this.provider,
    required this.extractionMethod,
    required this.extractionNote,
    required this.submittedText,
    required this.candidatesTruncated,
    required this.claims,
  });

  factory FactCheckReportModel.fromJson(Map<String, dynamic> json) =>
      FactCheckReportModel(
        id: json['id'] as String? ?? '',
        verdict: json['verdict'] as String? ?? 'unverified',
        provider: json['provider'] as String? ?? '',
        extractionMethod: json['extraction_method'] as String? ?? '',
        extractionNote: json['extraction_note'] as String? ?? '',
        submittedText: json['submitted_text'] as String? ?? '',
        candidatesTruncated: json['candidates_truncated'] as bool? ?? false,
        claims: (json['claims'] as List? ?? const [])
            .whereType<Map>()
            .map((item) => FactCheckClaimModel.fromJson(
                  Map<String, dynamic>.from(item),
                ))
            .toList(),
      );
}
