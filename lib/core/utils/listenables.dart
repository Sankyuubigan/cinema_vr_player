import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Combines two ValueListenableBuilders into one to avoid deep nesting.
class ValueListenableBuilder2<A, B> extends StatelessWidget {
  final ValueListenable<A> firstListenable;
  final ValueListenable<B> secondListenable;
  final Widget Function(BuildContext, A, B, Widget?) builder;
  final Widget? child;

  const ValueListenableBuilder2({
    super.key,
    required this.firstListenable,
    required this.secondListenable,
    required this.builder,
    this.child,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<A>(
      valueListenable: firstListenable,
      builder: (context, a, _) {
        return ValueListenableBuilder<B>(
          valueListenable: secondListenable,
          builder: (context, b, __) => builder(context, a, b, child),
        );
      },
    );
  }
}