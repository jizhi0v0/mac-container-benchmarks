#!/usr/bin/env bash
# Generates the C++ sources used by Dockerfile.build. Deterministic, so the
# build fixture is identical on every arm.
#
# C++ with <regex>/<algorithm> instantiations rather than plain C: 40 trivial C
# files compiled in 0.2s total, which made the "warm rebuild" metric measure
# nothing. Each of these takes roughly a second, so the compile step is a real
# CPU load that the VM has to schedule.
set -euo pipefail
DEST="${1:?usage: gen_app.sh <dest>}"
N="${N:-48}"

mkdir -p "$DEST"

for i in $(seq 1 "$N"); do
  cat > "$DEST/mod$i.cpp" <<EOF
#include <regex>
#include <string>
#include <vector>
#include <algorithm>
#include <map>
#include <cstdint>

namespace mod$i {
template <typename T>
struct Acc {
  std::vector<T> v;
  void push(T x) { v.push_back(x); std::sort(v.begin(), v.end()); }
  T sum() const { T s{}; for (auto& e : v) s += e; return s; }
};

static std::regex pat(R"((\w+)-(\d+)-([a-f0-9]{4}))");

uint64_t step(uint64_t x) {
  Acc<uint64_t> a; Acc<double> b;
  std::map<std::string, uint64_t> m;
  for (int k = 0; k < 32; ++k) {
    x ^= x << 13; x ^= x >> 7; x ^= x << 17;
    x += uint64_t($i) * uint64_t(k);
    a.push(x); b.push(double(x % 1000));
    m["k" + std::to_string(k % 8)] += x;
  }
  std::string s = "mod$i-" + std::to_string(x % 1000) + "-abcd";
  std::smatch mt;
  if (std::regex_match(s, mt, pat)) x += mt[2].str().size();
  for (auto& kv : m) x ^= kv.second;
  return x + a.sum() + uint64_t(b.sum());
}
}  // namespace mod$i

extern "C" uint64_t mod${i}_step(uint64_t x) { return mod$i::step(x); }
EOF
done

{
  echo '#include <cstdio>'
  echo '#include <cstdint>'
  echo 'extern "C" {'
  for i in $(seq 1 "$N"); do echo "uint64_t mod${i}_step(uint64_t);"; done
  echo '}'
  echo 'int main(){ uint64_t x = 0x12345678ULL;'
  for i in $(seq 1 "$N"); do echo "  x = mod${i}_step(x);"; done
  echo '  std::printf("%llu\n",(unsigned long long)x); return 0; }'
} > "$DEST/main.cpp"

cat > "$DEST/Makefile" <<'EOF'
CXXFLAGS = -O2 -std=c++17 -Wall
SRCS = $(wildcard *.cpp)
OBJS = $(SRCS:.cpp=.o)

all: bench

bench: $(OBJS)
	$(CXX) $(CXXFLAGS) -o $@ $(OBJS)

clean:
	rm -f $(OBJS) bench
EOF

echo "generated $N C++ modules + main.cpp + Makefile in $DEST"
