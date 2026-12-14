import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createScanner, SyntaxKind } from 'typescript/unstable/ast';

// Translate only exampleRoot's straight-line program. Unsupported expressions
// must fail here instead of silently dropping an operation from the proof.
export function chainTheorem() {
  const source = readFileSync(new URL('../src/index.ts', import.meta.url), 'utf8');
  const scanner = createScanner(true, undefined, source);
  const tokens = [];
  while (scanner.scan() !== SyntaxKind.EndOfFile) tokens.push(scanner.getTokenText());
  let at = tokens.indexOf('exampleRoot') - 1;
  function expect(...items) {
    for (const item of items) assert.equal(tokens[at++], item, `Expected ${item} in exampleRoot`);
  }
  function expression() {
    const token = tokens[at++];
    if (token === 'x' || /^m\d+$/.test(token)) return token;
    assert.equal(token, 'squareAndMultiply');
    expect('(');
    const base = expression();
    expect(',');
    const bits = tokens[at++];
    assert.match(bits, /^[1-9]\d{0,2}$/);
    expect(',');
    const factor = expression();
    expect(')');
    return `(step ${base} ${bits} ${factor})`;
  }
  expect('const', 'exampleRoot', '=', '(', 'x', ':', 'bigint', ')', '=>', '{');
  const body = [];
  while (tokens[at] === 'const') {
    expect('const');
    const name = tokens[at++];
    assert.match(name, /^m\d+$/);
    expect('=');
    body.push(`  let ${name} := ${expression()}`);
    expect(';');
  }
  expect('return');
  body.push(`  ${expression()}`);
  expect(';', '}', ';');
  return `import Sloth
def extracted (step : Nat → Nat → Nat → Nat) (x : Nat) :=
${body.join('\n')}

-- Equality for every step, including both modular and exponent interpretations.
example (step : Nat → Nat → Nat → Nat) (x : Nat) :
    extracted step x = Sloth.chain step x := by rfl
`;
}
