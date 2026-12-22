// Writes the expected results of the Swift calculator tests, computed by mathjs 15.0.0 with the line rules of
// notepadcalculator.com (see sheet.mjs). Run from this folder after `npm install`:
//
//   node generate.mjs ../../Packages/VoiceNotesCore/Tests/VoiceNotesCoreTests/Resources/calculator-cases.json
import { writeFileSync } from 'node:fs'
import { evaluateSheet } from './sheet.mjs'

// Notepad Calculator's welcome note.
const welcomeNote = `Notepad meet Calculator
-----------------------

 - mix text with sums
 - a sane way to do multi-step calculations

Examples
--------

Edit these, or delete them all and start from scratch...

# Example 1: Time

How many weeks in a month?
  52 / 12

How many weekdays in a month?
  * 5

# Example 2: Monitor specs (demonstrates variables)

Use variables to represent full HD resolution:
  horizontal = 1920
  vertical = 1080

Calculate total pixels:
  pixels = horizontal * vertical

Basic trigonometry to figure out the pixel density:
  inches = 23
  dpi = sqrt(horizontal^2 + vertical^2) / inches

# Example 3: Accounting (demonstrates lists)

This example demonstrates the use of lists, let's create a list of income sources:
  4000 # salary
  600 # investment income

You can refer to the previous list of consecutive numbers using a special variable called above:
  income = above
  sum(income)

Now let's create a list of expenses:
  1500 # rent
  350 # utility bills
  210 # council tax
  400 # groceries
  300 # meals out
  600 # travel and other spending

expenses = above
sum(expenses)

amountSaved = sum(income) - sum(expenses)
fractionSaved = amountSaved / sum(income)`

// Notes of several lines: lists, `above`, `ans`, continuation lines, variables and functions.
const notes = [
  welcomeNote,
  'Groceries\n- milk 2\n\n10\n20\n30\nsum(above)\nmean(above)\n* 2\nans / 4',
  '1\n2\nsum(above)\n\n3\n4\nsum(above)\nabove',
  '5\n  + 3\n  - 1\n  * 2\n  / 7\ntext line\n  * 10',
  '-5\n- 3\n-0\n+ 0',
  'x = 3\ny = x^2 + 1\nf(t) = t * x\nf(2)\nf(y)\nx = 10\nf(2)',
  'a = [1, 2, 3]\na[2]\na[end]\na[2] = 7\na\na[5] = 1\na',
  'm = [[1, 2], [3, 4]]\nm[1, :]\nm[:, 2]\nm * m\ninv(m)\ndet(m)\nm\'',
  '100\n10%\n100 + 10%\n200 - 25%\n50 * 10%\n10% + 5',
  'price = 1200 # laptop\ntax = 16%\ntotal = price + price * tax\ntotal / 12 # monthly',
  '# Header !orange\nvalue = 4 # note !green\n2 ^ 10\n1e13\n0.00001\n123456.7891234',
  'NaN\nInfinity\n-Infinity\n1/0\n0/0\n2 * NaN',
  'r = 10:13\nsum(r)\nr .^ 2\nsize(r)',
  'true\n5 > 3\n5 > 3 ? 10 : 20\nnot true\n1 < 2 < 3',
  'x = 5; x + 1\nx\nans',
  '3\n4\n\nabove\nsum(above) # the list before',
  '\t5\n  6\n\t+ 1',
  'precio = 1500\ncantidad = 3\nprecio * cantidad\n* 1.16',
  'f(x, y) = x + y\nf(1)\nf(1, 2)\ng(n) = n <= 1 ? 1 : n * g(n - 1)\ng(5)',
  'hours = 7.5\nrate = 22\nhours * rate\n* 5\n* 4.33',
  'Lunch 12\n12\n8.5\n15\ntotal = sum(above)\ntotal / 3',
  '2(3 + 4)\n(1 + 2)(3 + 4)\n2pi\n3 x\nx = 2\n3 x\n1/2x\n8 pi / 2 pi',
  'price = 2,020,000\nprice * 2\n* 1.5\n1,234.5 + 0.5\n12,345,678.9 - 1',
  '1,000\n2,500\nsum(above)\n[1,000, 2]\n[0,500]\nmax(1, 234)\nmax(1,234)',
  '1,000,0000\n1234,567\n1,23\n0x1,000\n1.5,000\n1e1,000\n-1,000 + 1',
]

// Single expressions, each evaluated on its own.
const expressions = [
  '1 + 2', '7 - 10', '6 * 7', '22 / 7', '2 ^ 10', '2 ^ -2', '-2 ^ 2', '2 ^ 3 ^ 2', '(-2) ^ 2', '(-8) ^ (1/3)',
  '10 mod 3', '-5 % 3', '5 mod -3', '7 mod 0', '3 mod 0.5', '5.5 % 2', '10%', '25% * 80', '1.5e3', '4.5E-3',
  '.5', '1.', '0x1F', '0b101', '0o17', '0xff.8', '1_000', '1,000', '1 000', '3!', '0!', '2.5!', '(-1)!', '3!!',
  '-3!', '2^3!', '5 ! + 1', 'sqrt(16)', 'sqrt(2)', 'sqrt(-4)', 'cbrt(27)', 'cbrt(-8)', 'abs(-3.5)', 'exp(1)',
  'expm1(1e-10)', 'log(100)', 'log(100, 10)', 'log(8, 2)', 'log(-1)', 'log(0)', 'log10(1000)', 'log2(1024)',
  'log1p(1)', 'sign(-3)', 'sign(0)', 'square(9)', 'cube(3)', 'round(2.5)', 'round(-2.5)', 'round(1.005, 2)',
  'round(3.14159, 3)', 'round(-0.1)', 'round(0.1 * 3, 15)', 'floor(-2.5)', 'floor(0.1 * 3 * 10)', 'ceil(2.1)',
  'ceil(1.0000000000001)', 'floor(1.23456, 2)', 'ceil(1.23456, 2)', 'fix(-2.7)', 'fix(2.7)', 'fix(-2.789, 1)',
  'round(2.5, 16)', 'round(2.5, 1.5)', 'sin(pi)', 'cos(pi)', 'tan(pi / 4)', 'sin(pi / 6)', 'asin(1)', 'asin(2)',
  'acos(0.5)', 'atan(1)', 'atan2(1, 1)', 'sec(0)', 'csc(1)', 'cot(1)', 'asec(2)', 'acsc(2)', 'acot(0)',
  'sinh(1)', 'cosh(1)', 'tanh(1)', 'sech(1)', 'csch(1)', 'coth(1)', 'asinh(1)', 'acosh(2)', 'acosh(0.5)',
  'atanh(0.5)', 'asech(0.5)', 'acsch(1)', 'acoth(2)', 'acoth(0.5)', 'gamma(0.5)', 'gamma(5)', 'gamma(-1.5)',
  'factorial(170)', 'factorial(171)', 'factorial(20)', 'combinations(10, 3)', 'combinations(5.5, 2)',
  'permutations(5)', 'permutations(5, 2)', 'permutations(5, 6)', 'gcd(12, 18)', 'gcd(12, 18, 8)', 'gcd([12, 18])',
  'gcd(2.5, 5)', 'lcm(4, 6)', 'lcm(4, 6, 10)', 'hypot(3, 4)', 'hypot([3, 4])', 'hypot(3, 4, 12)', 'nthRoot(27, 3)',
  'nthRoot(-8, 3)', 'nthRoot(-8, 2)', 'nthRoot(16)', 'nthRoot(16, -2)', 'isPrime(7)', 'pi', 'PI', 'e', 'E', 'tau',
  'phi', 'LN2', 'LN10', 'LOG2E', 'LOG10E', 'SQRT1_2', 'SQRT2', 'Infinity', 'NaN', 'true + 1', 'true', 'null',
  'null ?? 5', '3 ?? 5', 'false and undefinedName ? 1 : 2', '0 & undefinedName', '5 & 3', '5 | 3', '5 ^| 3', '~5',
  '1 << 3', '-16 >> 2', '-16 >>> 2', '2.5 & 1', '0.1 + 0.2', '0.1 + 0.2 == 0.3', '1/3', '2/3', '1e21', '1e400',
  '-1e400', '1234567890123', '999999999999.9999', '100000000000.5', '0.0001', '0.00009999', '-1234.5678',
  '123456789.123456789', '999999.9999999', '1.0000005', '0.0078125', '-0.0000001234', '2 > 1', 'compare(1, 2)',
  'compare(2, 2)', 'equal(1, 1)', '[1, 2, 3]', '[[1, 2], [3, 4]]', '[1, [2, 3]]', '[[1, 2], [3]]', '[1, 2,]', '[]',
  '[1, 2; 3, 4]', '[1, 2] + 1', '[1, 2] + [3, 4]', '[1, 2] + [1, 2, 3]', '[[1, 2], [3, 4]] + [10, 20]',
  '[[1], [2]] + [10, 20]', '[1, 2] * 2', '[1, 2] * [3, 4]', '[[1, 2], [3, 4]] * [[1], [1]]', '[1, 2] * [[1, 2], [3, 4]]',
  '[[1, 2], [3, 4]] * [1, 1]', '[1, 2] / 2', '2 / [1, 2]', '[[1, 2], [3, 4]] / [[1, 2], [3, 4]]',
  '[[1, 2], [3, 4]] ^ 2', '[[1, 2], [3, 4]] ^ -1', '[1, 2] ^ 2', '[1, 2] .^ 2', '2 .^ [1, 2]', '[1, 2] .* [3, 4]',
  '[1, 2] ./ [4, 8]', '-[1, 2]', '[true, false] + 1', '[1, 2] < 2', '[1, 2] == [1, 3]', '[5, 7] % 3',
  'mod([5, 7], 3)', '[1, 2]\'', '[[1, 2], [3, 4]]\'', '[1, 2, 3][2]', '[1, 2, 3][end]', '[1, 2, 3][[1, 3]]',
  '[1, 2, 3][2:3]', '[1, 2, 3][0]', '[1, 2, 3][4]', '[1, 2, 3][1.5]', '[[1, 2], [3, 4]][2, 1]',
  '[[1, 2], [3, 4]][1, :]', '[[1, 2], [3, 4]][:, 2]', '[[1, 2], [3, 4]][2]', '[1, 2, 3][[true, false, true]]',
  '1:4', '4:-1:1', '0:0.1:0.3', '1:0', '0:0.25:1', 'range(1, 4)', 'range(1, 4, 0.5)', 'range(1, 5, 2, false)',
  'range(5, 1)', 'range(1, 4, false)', 'sum(1, 2, 3)', 'sum([1, 2, 3])', 'sum([])', 'sum()', 'sum([1, 2], [3, 4])',
  'sum([[1, 2], [3, 4]])', 'sum([[1, 2], [3, 4]], 1)', 'sum([[1, 2], [3, 4]], 2)', 'sum(true, 2)', 'prod([1, 2, 3, 4])',
  'prod([])', 'prod([[1, 2], [3, 4]], 1)', 'mean(2, 4)', 'mean([1, 2, 3, 4])', 'mean([])', 'mean([[1, 2], [3, 4]], 2)',
  'median([3, 1, 2, 4])', 'median(3, 1, 2)', 'median([1, NaN])', 'median([])', 'min(3, 1, 2)', 'max(3, 1, 2)',
  'max([1, 5, 3])', 'max([])', 'max(1, NaN, 3)', 'max(1, [5, 3])', 'max([1, 2], [3, 4])', 'max([[1, 5], [3, 2]], 1)',
  'max([[1, 5], [3, 2]], 2)', 'min([[1, 2], [0, 9]])', 'min(3, true)', 'std([1, 2, 3, 4])', 'std(5)',
  'std([1, 2, 3, 4], "uncorrected")', 'std([[1, 2], [3, 4]], 1)', 'variance([1, 2, 3, 4])', 'variance([5])',
  'variance([1, 2, 3, 4], "biased")', 'mode([1, 2, 2, 3, 3])', 'mode(1, 2, 2)', 'mode([])', 'mad([1, 2, 3, 4])',
  'quantileSeq([1, 2, 3, 4], 0.5)', 'quantileSeq([1, 2, 3, 4], [0.25, 0.75])', 'quantileSeq([4, 1, 3, 2], 3)',
  'quantileSeq([3, 1, 2], 0.5, true)', 'cumsum([1, 2, 3])', 'cumsum([])', 'cumsum([[1, 2], [3, 4]])',
  'cumsum([[1, 2], [3, 4]], 2)', 'count([1, 2, 3])', 'count(5)', 'size(5)', 'size([])', 'size([[1, 2, 3], [4, 5, 6]])',
  'transpose([[1, 2], [3, 4]])', 'transpose([1, 2])', 'transpose(5)', 'det([[1, 2], [3, 4]])', 'det([5])',
  'det([[5]])', 'det([[2, 0, 1], [1, 3, 2], [1, 1, 1]])', 'det([[0, 1, 2], [1, 0, 3], [4, -3, 8]])',
  'inv([[1, 2], [3, 4]])', 'inv([2])', 'inv(4)', 'inv([[1, 2], [2, 4]])', 'inv([[2, 0, 1], [1, 3, 2], [1, 1, 1]])',
  'trace([[1, 2], [3, 4]])', 'trace([[1, 2], [3, 4], [5, 6]])', 'diag([1, 2])', 'diag([[1, 2], [3, 4]])',
  'identity(2)', 'identity(2, 3)', 'identity([2])', 'zeros(2)', 'zeros(2, 3)', 'zeros()', 'ones([2, 2])',
  'ones(2, 0)', 'concat([1, 2], [3])', 'concat([[1, 2]], [[3, 4]])', 'concat([[1, 2]], [[3, 4]], 1)',
  'flatten([[1, 2], [3, 4]])', 'sort([3, 1, 2])', 'sort([3, 1, 2], "desc")', 'sort([[3, 1], [2, 4]])',
  'dot([1, 2], [3, 4])', 'dot([[1], [2]], [[3], [4]])', 'cross([1, 0, 0], [0, 1, 0])', 'cross([1, 2], [3, 4])',
  'norm([3, 4])', 'norm(-5)', 'norm([1, -2, 3], 1)', 'norm([1, -2, 3], Infinity)', 'norm([[1, 2], [3, 4]])',
  'norm([[1, 2], [3, 4]], "fro")', 'norm([[1, 2], [3, 4]], 1)', 'norm([[1, 2], [3, 4]], Infinity)',
  'abs([-1, 2])', 'sqrt([4, 9])', 'round([1.234, 5.678], 1)', 'floor([0.5, 1.5])', 'factorial([3, 4])',
  'log10([10, 100])', 'unaryMinus(3)', 'add(1, 2, 3)', 'multiply(2, 3, 4)', 'subtract(5, 2)', 'divide(1, 4)',
  'pow(2, 8)', 'number("12")', 'number(true)', 'log([1, 10], 10)', 'f(x) = x^2', 'sqrt', 'x', 'ans', 'above',
  '5 to cm', '"abc"', '"5" + 1', '{a: 1}', 'a.b', 'sqrt(4)(2)', '2(3)', '(1 + 2)(3 + 4)', '2 pi', '1/2 pi',
  '1/2(3)', '8 / 2 (1 + 1)', '-1/2 pi', '2 ^ 1/2', '3 + 4 * 2 / (1 - 5) ^ 2 ^ 3', '((((1))))', '1 +', '* 5',
  '()', '1 2', '(1)(2)', '2 e', '2e', '2e+', '1.2.3', '5 in', '# just a comment', '   ', '1 # one', 'x # = 2',
  '1; 2', 'a = b = 3', 'sqrt(4) = 2', 'f(1) = 2', 'Comprar 2 kg de harina', 'How many weeks in a month?',
  'Meeting at 10:30', '10:30', '2024-01-15', '- [ ] buy milk', '1. Milk', '50% of 20',
  // Edge cases found by comparing random sheets with mathjs.
  'ceil(min(false))', 'min(false, -1)', 'max([true, false]) + 0', 'min([true, 0.5])', 'median(true, 3)',
  'median(-0.75, false, 8)', "false'", "[true, 2]'", '"5"\'', "null'", 'isPrime(4.5) + 0', 'isPrime(NaN) + 0',
  'sign(NaN)', '~[true, 2]', 'norm(3, 2)', 'sort([true, 0.5])', 'min([1, 2], true)', 'sum([[1, 2], [3, 4]], true)',
  'max([[1, 2], [3, 4]], "1")', 'min([[0.25, pi], [7, 1]], false)', 'cumsum([[1, 2], [3, 4]], true)',
  'max([[NaN, 1], [2, 3]], 1)', '-[[1.5, 0], [0, -2]]', '-0', 'trace(true) | 7', 'count(false)', 'count(12)',
  'mode(true, 1, "1", 1)', 'mode(true, true, 1)', 'sum(true)', 'sum(false, 2)', 'prod(true)', 'nthRoot(100, [2, 10])',
  'round(1.2345, [1, 2])', 'round([1.25, 2.5], [1, 0])', 'floor(1.25, [1])', 'gcd([4, 6, 8])', 'gcd([4])',
  'lcm([4, 6])', 'dot([], [])', 'det([])', 'det([[]])', 'det(false)', 'inv([2])', '10 / [false]', '[1, 2] / [2]',
  '[2] and 0', '0 and [2]', '[0, 2] and false', '[] + [1]', '[[]] + [1]', 'NaN ^ 0.5', '(-2) ^ NaN', 'NaN ^ 2',
  '1 ^ Infinity', 'and(3 < e)', '(0x10)% and (3 < e)', 'and(1)', '0 << [1e-5, 0.1]', '[1e-5, 100] << 0',
  'quantileSeq([false, false, true], 0)', 'quantileSeq([1, 2, 3, 4], 3)', 'gamma(0.3)', 'gamma(-1.5)',
  'gamma(90.5)', '4.5!', 'cumsum([1, 2], 1, 2)', 'std([2, 7], "biased")',
]

const cases = notes.map((text) => ({ text, results: evaluateSheet(text) }))
for (const text of expressions) {
  cases.push({ text, results: evaluateSheet(text) })
}
const output = process.argv[2]
if (!output) {
  console.error('Usage: node generate.mjs <output.json>')
  process.exit(1)
}
writeFileSync(output, JSON.stringify({ generator: 'scripts/calculator-oracle', mathjs: '15.0.0', cases }, null, 1) + '\n')
console.log(`Wrote ${cases.length} cases to ${output}`)
