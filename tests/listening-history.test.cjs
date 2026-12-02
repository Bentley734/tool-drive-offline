const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const window = {};
vm.runInNewContext(fs.readFileSync(path.join(__dirname, '../macOS App/listening-history-recorder.js'), 'utf8'), {window});

function fixture() {
  let now = 0;
  const playedAt = Date.UTC(2026, 11, 2);
  const records = [];
  const recorder = window.createListeningHistoryRecorder({
    monotonic: () => now,
    wallTime: () => playedAt + now,
    record: (epoch, entry) => { records.push(JSON.parse(JSON.stringify({epoch, ...entry}))); return true; },
  });
  const track = {historyTrackId:'first', historyKind:'live', title:'Sober', context:'1993-07-20 · Shenandoah Downs',
    status:'playing', elapsed:0, duration:312, historySeekId:0};
  function tick(wallSeconds, changes = {}) {
    now += wallSeconds * 1000;
    Object.assign(track, changes);
    recorder.observe(track);
  }
  return {records, recorder, playedAt, tick};
}

{
  const {records, recorder, playedAt, tick} = fixture();
  tick(0);
  tick(45, {elapsed:45});
  assert.deepEqual(records, [], 'Consent is required');
  recorder.configure({enabled:true, epoch:'consent-1'});
  tick(0);
  tick(29, {elapsed:74});
  assert.deepEqual(records, [], 'Pre-consent time and plays below the threshold do not count');
  tick(1, {elapsed:75});
  assert.deepEqual(records, [{epoch:'consent-1', id:'consent-1_first', kind:'live', title:'Sober',
    context:'1993-07-20 · Shenandoah Downs', playedAt:playedAt + 45000, seconds:30}]);
  tick(4, {elapsed:79});
  assert.equal(records.length, 1, 'Progress is batched');
  tick(0, {status:'paused'});
  assert.equal(records.at(-1).seconds, 34, 'Pausing flushes progress');
  assert.equal(records.at(-1).id, records[0].id, 'Progress upserts the original play');
  tick(20, {elapsed:79, status:'loading'});
  tick(1, {elapsed:80, status:'playing'});
  tick(30, {elapsed:110});
  assert.equal(records.at(-1).seconds, 64, 'Paused and stalled intervals are excluded');
  tick(2, {elapsed:112});
  tick(0, {historyTrackId:'replay', elapsed:0});
  assert.equal(records.at(-1).seconds, 66, 'Changing tracks flushes the prior track');
  tick(30, {elapsed:30});
  assert.equal(records.at(-1).id, 'consent-1_replay', 'A new play of the same track counts separately');
}

{
  const {records, recorder, tick} = fixture();
  recorder.configure({enabled:true, epoch:'first-consent'});
  tick(0, {historyKind:'studio', duration:46, title:'Litanie contre la Peur', context:'Fear Inoculum'});
  tick(1, {elapsed:44});
  tick(0, {historySeekId:1, historySeeking:true});
  tick(1, {historySeeking:false, elapsed:0});
  tick(22, {elapsed:22});
  tick(1, {historySeekId:2, elapsed:23});
  assert.deepEqual(records, [], 'Forward jumps and short tagged seeks add no listening time');
  tick(1, {elapsed:24});
  assert.equal(records.at(-1).seconds, 23, 'Short tracks count after half their duration');
  assert.equal(records.at(-1).kind, 'studio');
  recorder.configure({enabled:true, epoch:'after-clear'});
  tick(3, {elapsed:27});
  assert.equal(records.length, 1, 'Clearing drops in-flight samples');
  tick(23, {elapsed:50});
  assert.equal(records.at(-1).id, 'after-clear_first', 'Clearing scopes later progress to a fresh entry');
  assert.equal(records.at(-1).seconds, 23);
  recorder.configure({enabled:false, epoch:'disabled'});
  tick(45, {elapsed:95});
  recorder.flush();
  assert.equal(records.length, 2, 'Opting out drops pending samples and stops recording');
}

console.log('Listening history playback accounting passed');
