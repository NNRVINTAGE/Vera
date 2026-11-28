import 'package:flutter_test/flutter_test.dart';
import 'package:vera/main.dart';

void main() {
  testWidgets('VERA menampilkan halaman universal login', (WidgetTester tester) async {
    await tester.pumpWidget(const VeraApp());

    expect(find.text('VERA'), findsOneWidget);
    expect(find.text('Masuk'), findsOneWidget);
    expect(find.text('Daftar di sini'), findsOneWidget);
  });
}
