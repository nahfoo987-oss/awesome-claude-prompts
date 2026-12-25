import { readFileSync } from 'node:fs';
import test from 'node:test';
import assert from 'node:assert/strict';
import { Command, Option, Argument } from '../index.js';

function make(list, settings, flags = '--mode <name>', name = '[kind]') {
  return new Command()
    .exitOverride()
    .configureOutput({ writeErr: () => {} })
    .addOption(new Option(flags).choices(list, settings).env('HIVE_TASK_MODE'))
    .addArgument(new Argument(name).choices(list, settings));
}
const any = { ignoreCase: true };
const opt = (list, settings, ...args) => make(list, settings).parse(args, { from: 'user' }).opts().mode;
const arg = (list, settings, ...args) => make(list, settings).parse(args, { from: 'user' }).processedArgs[0];
const refused = { code: 'commander.invalidArgument', message: /Allowed choices are / };

test('the spelling comes from the list', () => {
  assert.equal(opt(['Debug', 'Release'], any, '--mode', 'RELEASE'), 'Release');
  assert.equal(opt(['Debug', 'Release'], any, '--mode', 'Debug'), 'Debug');
  assert.equal(arg(['Debug', 'Release'], any, 'debug'), 'Debug');
});
test('several values', () => {
  const p = make(['Debug', 'Release'], any, '--mode <names...>', '[kinds...]');
  p.parse(['RELEASE', 'debug', '--mode', 'debug', 'release'], { from: 'user' });
  assert.deepEqual(p.opts().mode, ['Debug', 'Release']);
  assert.deepEqual(p.processedArgs[0], ['Release', 'Debug']);
});
test('from the environment', () => {
  process.env.HIVE_TASK_MODE = 'release';
  try {
    assert.equal(opt(['Debug', 'Release'], any), 'Release');
  } finally {
    delete process.env.HIVE_TASK_MODE;
  }
});
test('an exact match wins, and a guess is refused', () => {
  for (const get of [(v) => opt(['a', 'A', 'b'], any, '--mode', v), (v) => arg(['a', 'A', 'b'], any, v)]) {
    assert.equal(get('A'), 'A');
    assert.equal(get('a'), 'a');
    assert.equal(get('B'), 'b');
  }
  assert.throws(() => opt(['Up', 'UP'], any, '--mode', 'up'), refused);
  assert.throws(() => arg(['Up', 'UP'], any, 'up'), refused);
  assert.throws(() => opt(['Up'], any, '--mode', 'down'), refused);
});
test('without the setting nothing changes', () => {
  for (const settings of [undefined, {}, { ignoreCase: false }]) {
    assert.throws(() => opt(['Up'], settings, '--mode', 'up'), refused);
    assert.throws(() => arg(['Up'], settings, 'up'), refused);
    assert.equal(opt(['Up'], settings, '--mode', 'Up'), 'Up');
    assert.ok(!make(['Up'], settings).helpInformation().includes('any case'));
  }
});
test('help and types', () => {
  const p = new Command()
    .addOption(new Option('--mode <m>', 'how').choices(['Up', 'Down'], any))
    .addArgument(new Argument('[kind]', 'what').choices(['x'], any));
  assert.match(p.helpInformation(), /how \(choices: "Up", "Down", any case\)/);
  assert.match(p.helpInformation(), /what \(choices: "x", any case\)/);
  const types = readFileSync(new URL('../typings/index.d.ts', import.meta.url), 'utf8');
  assert.equal(types.match(/ignoreCase\?/g)?.length >= 1, true);
});
