import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/app/config/app_config.dart';
import 'package:ottogo_fms_technician/app/config/app_environment.dart';
import 'package:ottogo_fms_technician/app/config/storage_identity.dart';
import 'package:ottogo_fms_technician/core/domain/failure/failure.dart';
import 'package:ottogo_fms_technician/core/domain/result/result.dart';
import 'package:ottogo_fms_technician/core/network/api_config.dart';
import 'package:ottogo_fms_technician/core/storage/data/secure_store_id_source.dart';
import 'package:ottogo_fms_technician/core/storage/domain/account_binding.dart';
import 'package:ottogo_fms_technician/core/storage/domain/storage_identity.dart';
import 'package:ottogo_fms_technician/core/storage/domain/store_lifecycle_models.dart';
import 'package:ottogo_fms_technician/core/storage/domain/workspace_admission.dart';

AccountStoreIdentity owner({
  StorageEnvironment environment = StorageEnvironment.development,
  String base = 'https://fms.example.invalid/api/',
  String account = 'account-a',
}) => AccountStoreIdentity(
  environment: environment, apiBase: Uri.parse(base), accountId: account,
);

WorkspaceIdentity workspace({
  AccountStoreIdentity? account,
  String organization = 'org-a',
  String group = 'group-a',
  String epoch = 'epoch-a',
}) => WorkspaceIdentity(
  owner: account ?? owner(), organizationId: organization,
  groupId: group, epoch: epoch,
);

final class _Catalog implements AccountBindingCatalog {
  AccountStoreBinding? forward;
  AccountStoreBinding? reverse;
  int lookups = 0;

  @override
  Future<Result<AccountStoreBinding?>> byOwner(AccountStoreIdentity owner) async {
    lookups++;
    return Result.ok(forward);
  }

  @override
  Future<Result<AccountStoreBinding?>> byId(StoreId id) async {
    lookups++;
    return Result.ok(reverse);
  }
}

final class _Reader implements BoundSentinelReader {
  StoreSentinel? sentinel;
  int calls = 0;
  void Function()? duringRead;

  @override
  Future<Result<StoreSentinel>> verifyClosed(AccountStoreBinding expected) async {
    calls++;
    duringRead?.call();
    final value = sentinel;
    return value == null ? const Result.error(SecurityFailure())
        : Result.ok(value);
  }
}

final class _Fixture {
  _Fixture() {
    catalog.forward = binding;
    catalog.reverse = binding;
    reader.sentinel = StoreSentinel(
      binding: binding, formatVersion: 1, schemaVersion: 1,
    );
  }
  final binding = AccountStoreBinding(owner: owner(), storeId: StoreId('1' * 32));
  final catalog = _Catalog();
  final reader = _Reader();
  late final verifier = BoundStoreVerifier(catalog, reader);

  Future<Result<AccountStoreBinding>> verify() =>
      verifier.verify(binding.owner, formatVersion: 1, schemaVersion: 1);
}

Matcher fails<T>(Failure failure) =>
    isA<Err<T>>().having((e) => e.failure, 'failure', failure);

void main() {
  test('validated API configuration maps to canonical account identity', () {
    final config = AppConfig(
      environment: AppEnvironment.development,
      nativeFlavor: 'development',
      apiBaseUrl: 'https://FMS.example.invalid:443/api/',
    );
    expect(storageIdentityFor(config, 'account-a'), owner());
    expect(owner(base: 'https://fms.example.invalid:8443/api/'), isNot(owner()));
    expect(owner(environment: StorageEnvironment.production), isNot(owner()));
    expect(owner(base: 'https://other.example.invalid/api/'), isNot(owner()));
    expect(owner(account: 'Account-a'), isNot(owner()));
    expect(owner().toString(), 'AccountStoreIdentity(redacted)');
  });

  test('API parser regression rejects malformed raw base and preserves bearer grammar', () {
    for (final invalid in [
      'http://fms.example.invalid/api/',
      'https://fms.example.invalid/api/v1/',
      'https://fms.example.invalid/api/\n',
      'https://user@fms.example.invalid/api/',
      'https://fms.example.invalid/api/?q=1',
    ]) {
      expect(() => ApiConfig(baseUrl: invalid), throwsArgumentError);
    }
    final api = ApiConfig(baseUrl: 'https://fms.example.invalid/api/');
    expect(api.endpoint('vehicles/by-plate/B%20123').path,
        '/api/vehicles/by-plate/B%20123');
    expect(isValidBearerToken('sample.token-1'), isTrue);
    expect(isValidBearerToken('sample.token\n'), isFalse);
  });

  test('explicit scope rejects empty, wildcard and unsafe identifiers', () {
    for (final value in ['', '*', ' org', 'org\n', '.', '..', 'org/group']) {
      expect(() => owner(account: value), throwsArgumentError);
      expect(() => workspace(organization: value), throwsArgumentError);
      expect(() => workspace(group: value), throwsArgumentError);
      expect(() => workspace(epoch: value), throwsArgumentError);
    }
    expect(() => owner(base: 'https://fms.example.invalid/'), throwsArgumentError);
    expect(SecureStoreIdSource().generate().value, matches(RegExp(r'^[0-9a-f]{32}$')));
  });

  test('matching forward reverse and sentinel yields closed verification only', () async {
    final f = _Fixture();
    expect(await f.verify(), isA<Ok<AccountStoreBinding>>());
    expect(f.catalog.lookups, 4);
    expect(f.reader.calls, 1);
  });

  test('missing or mismatched catalog never reaches the reader', () async {
    final f = _Fixture();
    f.catalog.forward = null;
    expect(await f.verify(), fails<AccountStoreBinding>(const NotFoundFailure()));
    f.catalog.forward = AccountStoreBinding(owner: owner(account: 'account-b'),
        storeId: f.binding.storeId);
    expect(await f.verify(), fails<AccountStoreBinding>(const SecurityFailure()));
    f.catalog.forward = f.binding;
    f.catalog.reverse = null;
    expect(await f.verify(), fails<AccountStoreBinding>(const SecurityFailure()));
    expect(f.reader.calls, 0);
  });

  test('sentinel identity and unsupported format or schema fail closed', () async {
    final f = _Fixture();
    for (final sentinel in [
      StoreSentinel(binding: AccountStoreBinding(owner: owner(account: 'account-b'),
          storeId: f.binding.storeId), formatVersion: 1, schemaVersion: 1),
      StoreSentinel(binding: AccountStoreBinding(owner: owner(),
          storeId: StoreId('2' * 32)), formatVersion: 1, schemaVersion: 1),
      StoreSentinel(binding: f.binding, formatVersion: 2, schemaVersion: 1),
      StoreSentinel(binding: f.binding, formatVersion: 1, schemaVersion: 2),
    ]) {
      f.reader.sentinel = sentinel;
      expect(await f.verify(), fails<AccountStoreBinding>(const SecurityFailure()));
    }
  });

  test('changed catalog during closed verification rejects publication', () async {
    final f = _Fixture();
    f.reader.duringRead = () => f.catalog.forward = null;
    expect(await f.verify(), fails<AccountStoreBinding>(const SecurityFailure()));
    f.catalog.forward = f.binding;
    f.reader.duringRead = () => f.catalog.reverse = null;
    expect(await f.verify(), fails<AccountStoreBinding>(const SecurityFailure()));
  });

  test('workspace admission matches owner organization group and epoch', () {
    final gate = WorkspaceAdmission();
    final ticket = gate.activate(workspace());
    expect(gate.accepts(ticket, workspace()), isTrue);
    for (final other in [
      workspace(account: owner(account: 'account-b')),
      workspace(organization: 'org-b'),
      workspace(group: 'group-b'),
      workspace(epoch: 'epoch-b'),
    ]) {
      expect(gate.accepts(ticket, other), isFalse);
    }
    expect(WorkspaceAdmission().accepts(ticket, workspace()), isFalse);
  });

  test('late read after switch and same-scope reentry cannot be published', () async {
    final gate = WorkspaceAdmission();
    final selected = workspace();
    final ticket = gate.activate(selected);
    final pending = Completer<Result<String>>();
    final read = gate.stageRead(ticket, selected, () => pending.future);
    gate.activate(workspace(group: 'group-b'));
    final fresh = gate.activate(selected);
    pending.complete(const Result.ok('synthetic'));
    expect(await read, fails<String>(const CancelledFailure()));
    expect(gate.accepts(ticket, selected), isFalse);
    expect(gate.accepts(fresh, selected), isTrue);
    gate.invalidate();
    var invoked = false;
    final denied = await gate.stageRead(fresh, selected, () async {
      invoked = true;
      return const Result.ok('synthetic');
    });
    expect(denied, fails<String>(const AuthorizationFailure()));
    expect(invoked, isFalse);
  });

  test('staged read success remains subject to explicit publication check', () async {
    final gate = WorkspaceAdmission();
    final selected = workspace();
    final ticket = gate.activate(selected);
    final result = await gate.stageRead(ticket, selected,
        () async => const Result.ok('synthetic'));
    expect(result, isA<Ok<String>>());
    gate.invalidate();
    expect(gate.accepts(ticket, selected), isFalse);
  });
}
