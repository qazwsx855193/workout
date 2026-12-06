import 'package:flutter_test/flutter_test.dart';
import 'package:interval_timer/workout/blocks.dart';
import 'package:interval_timer/workout/workout_plan.dart';

String shape(List<Block> blocks) => blocks
    .map(
      (b) => switch (b) {
        StepBlock() => '${b.phase.name}${b.sec}',
        RepeatBlock() => '${b.count}x(${shape(b.children)})',
      },
    )
    .join(' ');

void main() {
  late List<Block> root;

  setUp(() {
    root = [
      StepBlock.create(Phase.warmup, 600),
      RepeatBlock.create(
        count: 3,
        children: [
          StepBlock.create(Phase.work, 90),
          StepBlock.create(Phase.rest, 60),
        ],
      ),
      StepBlock.create(Phase.cooldown, 300),
    ];
  });

  test('childrenAt', () {
    expect(shape(childrenAt(root, [])), shape(root));
    expect(shape(childrenAt(root, [1])), 'work90 rest60');
    expect(() => childrenAt(root, [0]), throwsArgumentError);
  });

  test('replace nested step without touching the original', () {
    final before = shape(root);
    final edited = replaceBlock(root, [
      1,
      0,
    ], (childrenAt(root, [1])[0] as StepBlock).copyWith(sec: 120));
    expect(shape(edited), 'warmup600 3x(work120 rest60) cooldown300');
    expect(shape(root), before);
  });

  test('remove', () {
    expect(
      shape(removeBlock(root, [1, 1])),
      'warmup600 3x(work90) cooldown300',
    );
    expect(shape(removeBlock(root, [0])), '3x(work90 rest60) cooldown300');
  });

  test('append into root and into a repeat', () {
    final a = appendBlock(root, [], StepBlock.create(Phase.rest, 30));
    expect(shape(a).endsWith('cooldown300 rest30'), isTrue);
    final b = appendBlock(root, [1], StepBlock.create(Phase.work, 30));
    expect(shape(b), 'warmup600 3x(work90 rest60 work30) cooldown300');
    final c = appendBlocks(
      root,
      [1],
      const PyramidSpec(
        startSec: 30,
        peakSec: 60,
        stepSec: 30,
        restSec: 0,
      ).build(),
    );
    expect(
      shape(c),
      'warmup600 3x(work90 rest60 work30 work60 work30) cooldown300',
    );
  });

  test('reorder uses ReorderableListView index semantics', () {
    // Move warm-up to the end: newIndex is the length (before removal).
    expect(
      shape(reorderBlock(root, [], 0, 3)),
      '3x(work90 rest60) cooldown300 warmup600',
    );
    // Move cool-down to the front.
    expect(
      shape(reorderBlock(root, [], 2, 0)),
      'cooldown300 warmup600 3x(work90 rest60)',
    );
    // Swap inside the repeat.
    expect(
      shape(reorderBlock(root, [1], 1, 0)),
      'warmup600 3x(rest60 work90) cooldown300',
    );
  });

  test('duplicate deep-copies with fresh ids', () {
    final d = duplicateBlock(root, [1]);
    expect(
      shape(d),
      'warmup600 3x(work90 rest60) 3x(work90 rest60) cooldown300',
    );
    final original = d[1] as RepeatBlock;
    final copy = d[2] as RepeatBlock;
    expect(copy.id, isNot(original.id));
    expect(copy.children.first.id, isNot(original.children.first.id));
  });
}
