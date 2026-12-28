import 'package:app/models/allergen.dart';
import 'package:app/models/allergen_declaration.dart';
import 'package:flutter_test/flutter_test.dart';

const _milk = Allergen(id: 'milk', nameHe: 'חלב');
const _eggs = Allergen(id: 'eggs', nameHe: 'ביצים');
const _soy = Allergen(id: 'soy', nameHe: 'סויה');
const _catalog = [_milk, _eggs, _soy];

void main() {
  group('AllergenDeclaration (#687)', () {
    test('starts empty: every allergen is "not on the label"', () {
      const d = AllergenDeclaration.empty();
      expect(d.isEmpty, isTrue);
      expect(d.markOf('milk'), AllergenMark.notOnLabel);
    });

    test('toggleContains marks and unmarks', () {
      final d = const AllergenDeclaration.empty().toggleContains('milk');
      expect(d.contains, {'milk'});
      expect(d.markOf('milk'), AllergenMark.contains);
      expect(d.isEmpty, isFalse);
      expect(d.toggleContains('milk').contains, isEmpty);
    });

    test('toggleMayContain marks and unmarks', () {
      final d = const AllergenDeclaration.empty().toggleMayContain('eggs');
      expect(d.mayContain, {'eggs'});
      expect(d.markOf('eggs'), AllergenMark.mayContain);
      expect(d.toggleMayContain('eggs').mayContain, isEmpty);
    });

    test('marking "contains" after "may contain" keeps only "contains"', () {
      final d = const AllergenDeclaration.empty()
          .toggleMayContain('milk')
          .toggleContains('milk');
      expect(d.contains, {'milk'});
      expect(d.mayContain, isEmpty);
    });

    test('"may contain" cannot be added to a "contains" allergen', () {
      final d = const AllergenDeclaration.empty()
          .toggleContains('milk')
          .toggleMayContain('milk');
      expect(d.contains, {'milk'});
      expect(d.mayContain, isEmpty);
    });

    test('toggling returns a new value and leaves the old one unchanged', () {
      const before = AllergenDeclaration.empty();
      before.toggleContains('milk');
      expect(before.isEmpty, isTrue);
    });

    test('the sets cannot be changed from outside', () {
      final d = const AllergenDeclaration.empty().toggleContains('milk');
      expect(() => d.contains.add('eggs'), throwsUnsupportedError);
      expect(() => d.mayContain.add('eggs'), throwsUnsupportedError);
    });

    test('group puts every catalog allergen in exactly one group, in catalog order', () {
      final d = const AllergenDeclaration.empty()
          .toggleContains('soy')
          .toggleMayContain('eggs');
      final groups = d.group(_catalog);
      expect(groups.keys, AllergenMark.values);
      expect(groups[AllergenMark.contains], [_soy]);
      expect(groups[AllergenMark.mayContain], [_eggs]);
      expect(groups[AllergenMark.notOnLabel], [_milk]);
    });

    test('group of an empty declaration lists the whole catalog as not on the label', () {
      final groups = const AllergenDeclaration.empty().group(_catalog);
      expect(groups[AllergenMark.contains], isEmpty);
      expect(groups[AllergenMark.mayContain], isEmpty);
      expect(groups[AllergenMark.notOnLabel], _catalog);
    });

    test('group ignores marked ids that are not in the catalog', () {
      final groups = const AllergenDeclaration.empty()
          .toggleContains('gone')
          .group(_catalog);
      expect(groups[AllergenMark.contains], isEmpty);
      expect(groups[AllergenMark.notOnLabel], _catalog);
    });
  });
}
