---@meta _

--- [SHARED AND MENU]
---
--- Runs a benchmark on the given function, measuring the time it takes to execute a specified number of iterations.
---
--- Flushes all JIT traces before running, so results don't depend on previously benchmarked functions.
---
---@param name string The name of the benchmark.
---@param fn function The function to benchmark.
---@param iterations integer? The number of iterations per round, `1000` by default.
---@param rounds integer? The number of timed rounds, `5` by default.
---@return number best The best time per iteration in seconds.
---@return number mean The mean time per iteration in seconds.
---@return number allocated The bytes allocated per iteration.
function jit.bench(name, fn, iterations, rounds) end
