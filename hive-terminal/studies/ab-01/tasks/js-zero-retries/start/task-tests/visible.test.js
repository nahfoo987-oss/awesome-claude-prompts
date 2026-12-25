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

test('zero is a number of retries', () => {
  assert.deepEqual(run(['--retries', '3']), { retries: 3, verbose: true });
  assert.deepEqual(run(['--retries', '0']), { retries: 0, verbose: true });
  assert.deepEqual(run(['--no-retries']), { retries: false, quick: true });
});
