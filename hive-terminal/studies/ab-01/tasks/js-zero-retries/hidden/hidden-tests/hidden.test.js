import test from 'node:test';
import assert from 'node:assert/strict';
import { Command, Option } from '../index.js';

function run(args, change = () => {}) {
  const program = new Command();
  program
    .exitOverride()
    .configureOutput({ writeErr: () => {} })
    .option('--verbose')
    .addOption(new Option('--retries <n>').argParser(Number).implies({ verbose: true }))
    .addOption(new Option('--no-retries').implies({ quick: true }))
    .option('--quick');
  change(program);
  program.parse(args, { from: 'user' });
  return program.opts();
}

test('numbers', () => {
  assert.deepEqual(run(['--retries', '3']), { retries: 3, verbose: true });
  assert.deepEqual(run(['--retries', '0']), { retries: 0, verbose: true });
  assert.deepEqual(run(['--no-retries']), { retries: false, quick: true });
  assert.deepEqual(run([]), {});
});

function pair(args, parse, preset) {
  const program = new Command();
  const on = new Option('--color <name>').implies({ on: true });
  const off = new Option('--no-color').implies({ off: true });
  if (parse) on.argParser(parse);
  if (preset !== undefined) off.preset(preset);
  program.addOption(on).addOption(off).parse(args, { from: 'user' });
  return program.opts();
}
test('other values that look like nothing', () => {
  assert.deepEqual(pair(['--color', '']), { color: '', on: true });
  assert.equal(pair(['--color', 'x'], () => null).on, true);
  assert.equal(pair(['--color', 'x'], () => NaN).on, true);
});
test('an option that switches off can have a value of its own', () => {
  assert.deepEqual(pair(['--no-color'], undefined, 'never'), { color: 'never', off: true });
  assert.deepEqual(pair(['--color', 'red'], undefined, 'never'), { color: 'red', on: true });
  assert.deepEqual(pair(['--no-color'], undefined, 0), { color: 0, off: true });
  assert.deepEqual(pair(['--color', ''], undefined, 0), { color: '', on: true });
});
