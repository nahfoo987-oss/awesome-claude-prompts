import test from 'node:test';
import assert from 'node:assert/strict';
import { Command, Option } from '../index.js';

test('an option takes any case', () => {
  const program = new Command().addOption(
    new Option('--mode <name>').choices(['Debug', 'Release'], { ignoreCase: true }),
  );
  program.parse(['--mode', 'RELEASE'], { from: 'user' });
  assert.equal(program.opts().mode.toLowerCase(), 'release');
});
