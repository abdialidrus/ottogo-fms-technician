import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/domain/master_data.dart';
import 'package:ottogo_fms_technician/data/master_data_contract.dart';

void main() {
  final request = PageRequest(page: 1, limit: 10);
  const org = {'id': 'org', 'name': 'Example', 'code': 'EX', 'active': true,
    'users': [{'email': 'synthetic@example.invalid'}]};
  const source = {'id': 'source', 'name': 'Example', 'code': 'EX', 'type': 'future-type'};
  test('organization list/detail share entity without nested users', () {
    final page = parseMasterPage({'message': 'ok', 'data': [org],
      'pagination': {'total': 1, 'limit': 10, 'page': 1}}, request, parseOrganization, nested: true);
    expect(page.metadataFromServer, true);
    expect(page.items.single.id, 'org');
    expect(encodeOrganization(page.items.single).containsKey('users'), false);
    expect(parseOrganizationDetail({'data': org}, 'org').code, 'EX');
    expect(() => parseOrganizationDetail({'data': org}, 'other'), throwsA(isA<MasterFailure>()));
  });
  test('data source list uses request context and detail is root object', () {
    final page = parseMasterPage({'data': [source], 'total': 1}, request, parseDataSource, nested: false);
    expect(page.metadataFromServer, false);
    expect(page.limit, 10);
    expect(page.items.single.type, 'future-type');
    expect(parseDataSourceDetail(source, 'source').id, 'source');
    expect(() => parseDataSourceDetail({'data': source}, 'source'), throwsA(isA<MasterFailure>()));
  });
  test('reject inconsistent Swagger placeholders and wrong envelope', () {
    expect(() => parseMasterPage({'data': [source], 'total': 0}, request, parseDataSource, nested: false),
      throwsA(isA<MasterFailure>()));
    expect(() => parseMasterPage({'data': [org], 'pagination': {'total': 0, 'page': 0, 'limit': 0}},
      request, parseOrganization, nested: true), throwsA(isA<MasterFailure>()));
    expect(() => parseMasterPage({'data': [org], 'total': 1}, request, parseOrganization, nested: true),
      throwsA(isA<MasterFailure>()));
  });
  test('missing numeric values remain absent, bad values do not become zero', () {
    const model = {'id': 'model', 'brand': 'Example', 'model': 'M', 'active': true};
    expect(parseVehicleModel(model).tankCapacityL, isNull);
    expect(parseVehicleModel({...model, 'tankCapacityL': 0}).tankCapacityL, 0);
    expect(() => parseVehicleModel({...model, 'tankCapacityL': 'bad'}), throwsA(isA<MasterFailure>()));
  });
  test('type retains code and id; marker optional', () {
    final type = parseVehicleType({'id': 'id', 'code': 'DT', 'name': 'Example', 'active': false});
    expect(type.id, 'id');
    expect(type.code, 'DT');
    expect(type.active, false);
    expect(type.marker, isNull);
  });
  test('query omits legacy offset and disallows unsupported filter/sort', () {
    final q = PageRequest(page: 1, limit: 50, sortBy: 'name', active: false);
    expect(q.toQuery(sortFields: {'name'}, supportsActive: true),
      {'page': 1, 'limit': 50, 'sort_by': 'name', 'sort_dir': 'desc', 'active': false});
    expect(() => q.toQuery(sortFields: {'name'}, supportsActive: false), throwsArgumentError);
    expect(() => q.toQuery(sortFields: {'code'}, supportsActive: true), throwsArgumentError);
  });
}
