import std.lib;

type IntUnary = (int) -> int;
type IntSink = (int) -> void;

struct CallbackHolder {
  IntUnary op;
  IntSink on_done;
}

int apply_int(int x, (int) -> int fn) => fn(x);

R map_value<T, R>(T value, (T) -> R fn) => fn(value);

int combine(int a, int b, (int, int) -> int fn) => fn(a, b);

int overloaded_run(int x, (int) -> int fn) => fn(x);
double overloaded_run(double x, (double) -> double fn) => fn(x);

int g_offset = 10;

IntUnary make_adder() {
  return { auto x -> x + g_offset };
}

void expect(bool cond, int code) {
  if (!cond) std::exit(code);
}

int main() {
  // 1. Expected type inference from variable declaration and type alias
  IntUnary add1 = { auto x -> x + 1 };
  expect(add1(41) == 42, 1);

  IntUnary omittedParam = { x -> x * 2 };
  expect(omittedParam(21) == 42, 2);

  // 2. Paren arrow syntax (auto x) -> expr and (auto a, auto b) -> { ... }
  (int, int) -> int sub = (auto a, auto b) -> a - b;
  expect(sub(50, 8) == 42, 3);

  (int) -> int blockArrow = (auto n) -> {
    int t = n + 3;
    yield t * 2;
  };
  expect(blockArrow(18) == 42, 4);

  // 3. Standalone polymorphic auto closure reused at multiple concrete types
  auto polyDouble = { auto x -> x + x };
  int di = polyDouble(21);
  double dd = polyDouble(3.5);
  expect(di == 42 && dd > 6.9 && dd < 7.1, 5);

  // 4. Function call argument inference (direct, generic, overloaded)
  expect(apply_int(7, { auto n -> n * 6 }) == 42, 6);
  expect(map_value(20, { auto v -> v + 22 }) == 42, 7);
  expect(combine(10, 32, { auto a, auto b -> a + b }) == 42, 8);
  expect(overloaded_run(10, { auto n -> n + 5 }) == 15, 9);
  double od = overloaded_run(2.5, { auto d -> d * 2.0 });
  expect(od > 4.9 && od < 5.1, 10);

  // 5. Return expression inference and struct field initializer inference
  auto adder = make_adder();
  expect(adder(32) == 42, 11);

  int observed = 0;
  CallbackHolder holder = CallbackHolder{
    op: { auto x -> x * 3 },
    on_done: { auto v -> observed = v; }
  };
  holder.on_done(holder.op(14));
  expect(observed == 42, 12);

  return 0;
}
