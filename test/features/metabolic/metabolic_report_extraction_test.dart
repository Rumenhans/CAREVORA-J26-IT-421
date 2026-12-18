import 'dart:convert';

import 'package:carevora/features/metabolic/application/metabolic_risk_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  group('MetabolicRiskService.extractReport', () {
    test('uploads the report as multipart and parses the recognised values', () async {
      late http.Request sent;
      final client = MockClient((request) async {
        sent = request;
        return http.Response(
          jsonEncode({
            'success': true,
            'message': 'Read 2 value(s) from the report',
            'data': {
              'values': {'fastingGlucose': 112, 'sex': 'female'},
              'fields': [
                {
                  'key': 'fastingGlucose',
                  'label': 'Fasting glucose',
                  'value': 112,
                  'unit': 'mg/dL',
                  'sourceText': 'Glucose, fasting 6.2 mmol/L',
                  'originalValue': 6.2,
                  'originalUnit': 'mmol/L',
                },
              ],
              'warnings': ["Converted to the form's units: Fasting glucose."],
              'textSource': 'ocr',
            },
          }),
          200,
        );
      });

      final result = await http.runWithClient(
        () => MetabolicRiskService.extractReport(
            residentId: 7, bytes: utf8.encode('%PDF-1.4'), filename: 'lab.pdf', token: 'abc'),
        () => client,
      );

      expect(sent.method, 'POST');
      expect(sent.url.path, '/api/residents/7/metabolic-assessments/report-extraction');
      expect(sent.headers['Authorization'], 'Bearer abc');
      expect(sent.headers['content-type'], startsWith('multipart/form-data'));
      expect(sent.body, contains('filename="lab.pdf"'));
      expect(sent.body, contains('%PDF-1.4'));

      expect(result.values, {'fastingGlucose': 112, 'sex': 'female'});
      expect(result.textSource, 'ocr');
      expect(result.fields.single.wasConverted, isTrue);
      expect(result.fields.single.originalValue, 6.2);
      expect(result.warnings.single, contains('Converted'));
      expect(result.message, 'Read 2 value(s) from the report');
    });

    test('surfaces the server message when the report cannot be read', () async {
      final client = MockClient((_) async => http.Response(
            jsonEncode({'success': false, 'message': 'This PDF is password-protected.', 'errorCode': 'BAD_REQUEST'}),
            400,
          ));

      expect(
        () => http.runWithClient(
          () => MetabolicRiskService.extractReport(residentId: 1, bytes: [1, 2, 3], filename: 'r.pdf'),
          () => client,
        ),
        throwsA(isA<MetabolicApiException>()
            .having((e) => e.message, 'message', 'This PDF is password-protected.')
            .having((e) => e.statusCode, 'statusCode', 400)),
      );
    });

    test('explains an oversized upload', () async {
      final client = MockClient((_) async => http.Response('', 413));
      expect(
        () => http.runWithClient(
          () => MetabolicRiskService.extractReport(residentId: 1, bytes: [1], filename: 'big.jpg'),
          () => client,
        ),
        throwsA(isA<MetabolicApiException>().having((e) => e.message, 'message', contains('10 MB'))),
      );
    });
  });
}
