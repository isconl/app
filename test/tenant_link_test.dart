import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/api/client.dart';
import 'package:isconl/ui/nav_menu.dart' show productLabel;
import 'package:isconl/ui/widgets/tenant_link.dart';

void main() {
  test('tenant link states read the hub answer honestly', () {
    expect(tenantLinkStateOf(null), TenantLinkState.connected);
    expect(tenantLinkStateOf(ApiException(503, 'x')), TenantLinkState.notConfigured);
    expect(tenantLinkStateOf(ApiException(401, 'x')), TenantLinkState.signedOut);
    expect(tenantLinkStateOf(ApiException(500, 'x')), TenantLinkState.failed);
    expect(tenantLinkText('slate', TenantLinkState.notConfigured), contains('no slate link'));
  });

  test('printed product names: Deck is QDeck, Slate is xSlate', () {
    expect(productLabel('deck', 'Deck'), 'QDeck');
    expect(productLabel('canvas', 'Canvas'), 'QDeck');
    expect(productLabel('tasks', 'Slate'), 'xSlate');
    expect(productLabel('deck', 'Studio'), 'Studio');
  });
}
