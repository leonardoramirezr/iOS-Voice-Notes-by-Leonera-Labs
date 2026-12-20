// Notepad Calculator's line evaluation (function `CS` in the bundle of notepadcalculator.com) on top of
// mathjs 15.0.0, the version that site uses. It produces the expected results for the Swift calculator tests.
// One rule differs from the site, as in the app: `above` is always the last list, so on a line right below a
// list of numbers it is that list (the site gives the list before it there).
// The app also reads thousands separators in numbers (`2,020,000`), which mathjs does not: `withoutThousands`
// removes them first, with the same rule as the Swift lexer.
import { create, all } from 'mathjs'

const math = create(all)

// One to three digits not starting with 0, then groups of a comma and exactly three digits.
const thousands = /(?<![\w.$])([1-9]\d{0,2})((?:,\d{3})+)(?!\d)/g

export function withoutThousands (expression) {
  return expression.replace(thousands, (match, head, groups) => head + groups.replaceAll(',', ''))
}

export function evaluateSheet (text, locale = 'en-US') {
  const formatNumber = (e) =>
    (Math.abs(e) < 1e-4 || Math.abs(e) > 1e12) && e !== 0
      ? e.toLocaleString(locale, { maximumFractionDigits: 7, notation: 'scientific' })
      : e.toLocaleString(locale, { maximumFractionDigits: 6 })
  const operators = { '+': true, '-': true, '/': true, '*': true }
  const lines = text.split('\n')
  const answers = []
  const lists = []
  const scope = {}
  let inList = false
  let index = -1
  let lastNumberIndex
  for (const line of lines) {
    index++
    if (lists.length > 0) scope.above = lists[lists.length - 1]
    if (line.length === 0) {
      inList = false
      continue
    }
    const continues = operators[line.replace(/^ +/, '')[0]] &&
      lastNumberIndex !== undefined && answers[lastNumberIndex] !== undefined
    const expression = continues ? answers[lastNumberIndex] + line : line
    try {
      const value = math.evaluate(withoutThousands(expression), scope)
      // The site also shows units; the Swift calculator does not support them.
      if (typeof value === 'number') {
        answers[index] = value
        scope.ans = value
        lastNumberIndex = index
        if (inList) lists[lists.length - 1].push(value)
        else { lists.push([value]); inList = true }
      } else {
        inList = false
      }
      if (Array.isArray(value) || math.isMatrix(value)) {
        answers[index] = math.clone(value)
        scope.ans = value
      }
    } catch (error) {
      inList = false
    }
  }
  return lines.map((_, i) => (answers[i] === undefined ? '' : math.format(answers[i], formatNumber)))
}
