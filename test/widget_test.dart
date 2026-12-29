import 'package:bcv_monitor/services/update_service.dart';
import 'package:bcv_monitor/utils/number_utils.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parseFlexibleNumber handles Spanish and US formats', () {
    expect(parseFlexibleNumber('1.010,56'), closeTo(1010.56, 0.001));
    expect(parseFlexibleNumber('1,010.56'), closeTo(1010.56, 0.001));
    expect(parseFlexibleNumber('914,0218'), closeTo(914.0218, 0.0001));
    expect(parseFlexibleNumber('1072.55'), closeTo(1072.55, 0.001));
  });

  test('formatVeRate formats with Venezuelan separators', () {
    expect(formatVeRate(1010.56), '1.010,56');
    expect(formatVeRate(50.2), '50,20');
    expect(formatVeRate(null), 'N/A');
  });

  test('formatCentsInput formats ATM-style digits', () {
    expect(formatCentsInput(''), '');
    expect(formatCentsInput('5'), '0,05');
    expect(formatCentsInput('125'), '1,25');
    expect(formatCentsInput('123456'), '1.234,56');
  });

  test('UpdateService.compareVersions compares semantic versions accurately', () {
    expect(UpdateService.compareVersions('1.1.0', '1.0.0'), greaterThan(0));
    expect(UpdateService.compareVersions('v2.0.0', '1.9.9'), greaterThan(0));
    expect(UpdateService.compareVersions('1.0.1', '1.0.0'), greaterThan(0));
    expect(UpdateService.compareVersions('1.0.0', 'v1.0.0'), 0);
    expect(UpdateService.compareVersions('1.0.0', '1.0.1'), lessThan(0));
  });
}
