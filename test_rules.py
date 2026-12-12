"""v2.2 implementation verification (not clinical safety/accuracy validation).
All inference runs in CLIPS; Python supplies facts and independent expected outcomes.
Run: python test_rules.py
"""
import itertools
import json
import re
import subprocess
import sys
from pathlib import Path

import clips

ROOT = Path(__file__).resolve().parent
BASE = dict(age=28, diagnosed='yes', current='no', symptoms='yes', pregnant='no',
            allergy='neither', nose='neither', eyes='no',
            **{'interacting-meds': 'no'}, sedative='no', steroid='yes',
            priority='neither')


class Capture(clips.Router):
    def __init__(self):
        super().__init__('capture', 30)
        self.text = ''
    def query(self, name):
        return name in ('stdout', 'stdwrn', 'wtrace')
    def write(self, name, message):
        self.text += message


def oracle(d):
    """Separate finite decision table. Unknown preference != unknown safety input."""
    for key, acceptable in [('age', None), ('diagnosed', 'yes'), ('current', 'no'),
                            ('symptoms', 'yes'), ('pregnant', 'no')]:
        v = d.get(key, 'unknown')
        if v == 'unknown':
            return ('clarify', 'none', ())
        if key == 'age':
            if v < 18:
                return ('outside-scope', 'none', ())
        elif v != acceptable:
            return ({'diagnosed': 'outside-scope', 'current': 'current-treatment-review',
                     'symptoms': 'no-new-medicine', 'pregnant': 'consult'}[key], 'none', ())
    allergy = d.get('allergy', 'unknown')
    if allergy == 'unknown':
        return ('clarify', 'none', ())
    if allergy == 'both':
        return ('no-option', 'none', ())
    # These answers are collected together. Known review conditions outrank unknowns.
    if (d.get('nose') in ('unhealed', 'recent', 'both') or
            any(d.get(k) == 'yes' for k in ('eyes', 'interacting-meds', 'sedative'))):
        return ('consult', 'none', ())
    if any(d.get(k, 'unknown') == 'unknown' for k in ('nose', 'eyes', 'interacting-meds', 'sedative')):
        return ('clarify', 'none', ())
    fp, az = allergy != 'fp', allergy != 'az'
    if fp:
        if 'steroid' not in d:
            return ('clarify', 'none', ())
        fp = d['steroid'] != 'no'
    opts = tuple(k for k, keep in [('fp', fp), ('az', az)] if keep)
    if not opts:
        return ('no-option', 'none', ())
    if len(opts) == 1:
        return ('option', 'none', opts)
    if 'priority' not in d:
        return ('clarify', 'none', ())
    primary = {'fast': 'az', 'drowsiness': 'fp'}.get(d['priority'], 'none')
    if d['priority'] == 'neither' and d['steroid'] == 'yes':
        primary = 'fp'
    return ('compare', primary, opts)


class Harness:
    def __init__(self):
        self.env = clips.Environment()
        self.output = Capture()
        self.env.add_router(self.output)
        self.env.load(str(ROOT / 'rhinitis.clp'))
        # Read only scalar values across the Python/C boundary. Retaining fact
        # wrappers for the multislot result triggered ENVRNMNT8 in this host.
        self.env.build('''(deffunction test-result-values ()
          (do-for-all-facts ((?r result)) TRUE
            (return (create$ ?r:code ?r:primary ?r:options))))''')
        self.env.reset()
        self.checks = [(str(f['key']), str(f['trigger']), str(f['effect']),
                        str(f['drug']), str(f['source']))
                       for f in self.env.facts() if f.template.name == 'check']
        self.env.eval('(watch rules)')
        self.rules = set()
        self.knowledge = set()
        self.count = 0
    def run(self, name, data, expected=None):
        self.output.text = ''
        self.env.reset()
        for f in list(self.env.facts()):
            if f.template.name == 'mode':
                f.retract()
        # Use native modify here, avoiding clipspy's cached external fact modifier
        # retaining resources across thousands of reset cycles.
        self.env.eval('(do-for-all-facts ((?s session)) TRUE (modify ?s (phase screening)))')
        self.env.find_template('mode').assert_fact(value=clips.Symbol('batch'))
        template = self.env.find_template('answer')
        for k, v in data.items():
            template.assert_fact(key=clips.Symbol(k), value=clips.Symbol(v) if isinstance(v, str) else v)
        fired = self.env.run(300)
        assert fired < 300, ('loop', name)
        result_count = self.env.eval('(length$ (find-all-facts ((?r result)) TRUE))')
        assert result_count == 1, (name, result_count, self.output.text)
        values = tuple(map(str, self.env.eval('(test-result-values)')))
        got = (values[0], values[1], values[2:])
        want = oracle(data) if expected is None else expected
        assert got == want, (name, data, want, got, self.output.text)
        if got[0] in ('outside-scope', 'consult', 'current-treatment-review', 'no-new-medicine'):
            assert str(self.env.eval('(any-factp ((?c candidate)) TRUE)')) == 'FALSE', name
        opts = set(got[2])
        if data.get('allergy') in ('fp', 'both'):
            assert 'fp' not in opts, name
        if data.get('allergy') in ('az', 'both'):
            assert 'az' not in opts, name
        if data.get('steroid') == 'no':
            assert 'fp' not in opts, name
        # Incomplete answers must not be displayed as medicine suggestions.
        if got[0] == 'clarify':
            assert not opts, name
        assert str(self.env.eval('(any-factp ((?s session)) (eq ?s:phase done))')) == 'TRUE', name
        self.rules.update(re.findall(r'FIRE\s+\d+\s+([\w-]+):', self.output.text))
        for key, trigger, effect, drug, source in self.checks:
            query = (f'(any-factp ((?f finding)) (and (eq ?f:rule-id {key}) '
                     f'(eq ?f:effect {effect}) (eq ?f:drug {drug}) (eq ?f:source {source})))')
            if data.get(key) == trigger and str(self.env.eval(query)) == 'TRUE':
                self.knowledge.add((key, trigger, effect, drug))
        self.count += 1
        return dict(name=name, inputs=data, expected=dict(code=want[0], primary=want[1], options=want[2]),
                    actual=dict(code=got[0], primary=got[1], options=got[2]), passed=True)


def interactive_checks():
    prefix = ['28', 'yes', 'no', 'yes', 'no', 'neither', 'neither', 'no', 'no', 'no']
    cases = [
        ('normal first selection', prefix + ['yes', 'neither'], 'compare', ('Q11.', 'Q12.')),
        ('decline steroids skips priorities', prefix + ['no'], 'option', ('Q11.',)),
        ('conflicting preferences', prefix + ['yes', 'both'], 'compare', ('Q11.', 'Q12.')),
        ('underage short circuit', ['17'], 'outside-scope', ()),
        ('unknown age short circuit', ['unknown'], 'clarify', ()),
        ('no diagnosis', ['28', 'no'], 'outside-scope', ('Q2.',)),
        ('already using medicine', ['28', 'yes', 'yes'], 'current-treatment-review', ('Q3.',)),
        ('no symptoms', ['28', 'yes', 'no', 'no'], 'no-new-medicine', ('Q4.',)),
        ('pregnant short circuit', ['28', 'yes', 'no', 'yes', 'yes'], 'consult', ('Q5.',)),
        ('allergic to both', ['28', 'yes', 'no', 'yes', 'no', 'both'], 'no-option', ('Q6.',)),
        ('only FP skips priorities', ['28', 'yes', 'no', 'yes', 'no', 'az', 'neither', 'no', 'no', 'no', 'yes'], 'option', ('Q11.',)),
        ('only AZ skips steroid preference', ['28', 'yes', 'no', 'yes', 'no', 'fp', 'neither', 'no', 'no', 'no'], 'option', ()),
        ('invalid age reprompt', ['-1', 'abc', '28', 'yes', 'yes'], 'current-treatment-review', ('Q3.',)),
        ('invalid choice reprompt', ['28', 'maybe', 'yes', 'yes'], 'current-treatment-review', ('Q3.',)),
    ]
    results = []
    for name, answers, code, must_show in cases:
        proc = subprocess.run([sys.executable, str(ROOT / 'run.py'), '--debug'], input='\n'.join(answers) + '\n',
                              capture_output=True, text=True, timeout=10)
        expected_text = {
            'compare': 'You could consider:',
            'option': 'is the option that fits your answers',
            'no-option': ('Do not use either spray' if name == 'allergic to both'
                          else 'Neither spray fits'),
            'outside-scope': ('adults aged 18 and older' if name == 'underage short circuit'
                              else 'people already diagnosed with nasal allergies'),
            'clarify': 'We need a little more information',
            'current-treatment-review': 'You are already using allergy medicine.',
            'no-new-medicine': 'You have not reported any nasal symptoms right now.',
            'consult': 'Because you are pregnant or breastfeeding, ask a healthcare professional before using either spray.',
        }[code]
        assert proc.returncode == 0 and expected_text in proc.stdout, (name, proc.stdout, proc.stderr)
        patient_text, debug_text = proc.stdout.split('========== INTERNAL TEST INFORMATION ==========')
        plain = subprocess.run([sys.executable, str(ROOT / 'run.py')],
                               input='\n'.join(answers) + '\n', capture_output=True,
                               text=True, timeout=10)
        assert plain.returncode == 0 and plain.stdout.rstrip() == patient_text.rstrip(), name
        assert 'INTERNAL TEST INFORMATION' not in plain.stdout, name
        assert f'Decision: {code}\n' in debug_text
        assert 'For project testing only' in debug_text
        assert 'Primary discussion option:' in debug_text
        for technical in ('Decision:', 'Primary discussion option:', 'Options:', '[P]',
                          '[L1', '[L2', '[G1', 'prototype', 'screening', 'global pause',
                          'Candidate means', 'No automatic addition', 'Sources and project-policy'):
            assert technical.lower() not in patient_text.lower(), (name, technical)
        if code not in ('compare', 'option'):
            assert 'These suggestions use only' not in proc.stdout
        if name == 'pregnant short circuit':
            result_text = patient_text.split('========== YOUR RESULT ==========')[1].strip()
            assert result_text == '- Because you are pregnant or breastfeeding, ask a healthcare professional before using either spray.'
            assert 'Options: none\n' in debug_text
            assert '[pregnant; L1-L2; review]' in debug_text
        for token in must_show:
            assert token in proc.stdout, (name, token)
        assert 'Q13.' not in proc.stdout, name
        assert 'Ingredients for Q6:' not in proc.stdout, name
        assert 'Other ingredients:' not in proc.stdout, name
        if 'Before using Astepro:' in proc.stdout:
            assert 'Avoid alcohol' in proc.stdout and 'may make you sleepy' in proc.stdout
        if 'skips priorities' in name:
            assert 'Q12.' not in proc.stdout
        if name == 'only FP skips priorities':
            assert 'Q13.' not in proc.stdout and 'Q12.' not in proc.stdout
        if name == 'only AZ skips steroid preference':
            assert 'Q11.' not in proc.stdout and 'Q12.' not in proc.stdout
        if name == 'underage short circuit':
            assert 'Q2.' not in proc.stdout
        if name == 'already using medicine':
            assert 'Q4.' not in proc.stdout and 'Q11.' not in proc.stdout
        results.append(dict(name=name, code=code, patient_and_debug_modes=True, passed=True))
    return results


def main():
    h = Harness()
    focused = []
    fixed = [
        ('default preference', {}, ('compare', 'fp', ('fp', 'az'))),
        ('prioritize speed', {'priority': 'fast'}, ('compare', 'az', ('fp', 'az'))),
        ('avoid drowsiness', {'priority': 'drowsiness'}, ('compare', 'fp', ('fp', 'az'))),
        ('conflicting priorities', {'priority': 'both'}, ('compare', 'none', ('fp', 'az'))),
        ('unknown preference allowed', {'priority': 'unknown'}, ('compare', 'none', ('fp', 'az'))),
        ('undecided on steroid', {'steroid': 'unknown'}, ('compare', 'none', ('fp', 'az'))),
        ('decline steroid', {'steroid': 'no'}, ('option', 'none', ('az',))),
        ('removed Q13 no is ignored', {'az-warning': 'no'}, ('compare', 'fp', ('fp', 'az'))),
        ('removed Q13 unknown is ignored', {'az-warning': 'unknown'}, ('compare', 'fp', ('fp', 'az'))),
        ('FP allergy only', {'allergy': 'fp'}, ('option', 'none', ('az',))),
        ('AZ allergy only', {'allergy': 'az'}, ('option', 'none', ('fp',))),
        ('both allergies', {'allergy': 'both'}, ('no-option', 'none', ())),
        ('17 boundary', {'age': 17}, ('outside-scope', 'none', ())),
        ('18 boundary', {'age': 18}, ('compare', 'fp', ('fp', 'az'))),
        ('no diagnosis', {'diagnosed': 'no'}, ('outside-scope', 'none', ())),
        ('current treatment excluded', {'current': 'yes'}, ('current-treatment-review', 'none', ())),
        ('no symptoms', {'symptoms': 'no'}, ('no-new-medicine', 'none', ())),
        ('pregnancy', {'pregnant': 'yes'}, ('consult', 'none', ())),
        ('unhealed injury', {'nose': 'unhealed'}, ('consult', 'none', ())),
        ('recent ulcers/surgery', {'nose': 'recent'}, ('consult', 'none', ())),
        ('both nasal conditions', {'nose': 'both'}, ('consult', 'none', ())),
        ('eye history', {'eyes': 'yes'}, ('consult', 'none', ())),
        ('label-listed co-medication', {'interacting-meds': 'yes'}, ('consult', 'none', ())),
        ('sedative policy', {'sedative': 'yes'}, ('consult', 'none', ())),
        ('review overrides another unknown', {'eyes': 'yes', 'sedative': 'unknown'}, ('consult', 'none', ())),
        ('known risk overrides priority', {'eyes': 'yes', 'priority': 'fast'}, ('consult', 'none', ())),
    ]
    for name, change, want in fixed:
        focused.append(h.run(name, dict(BASE, **change), want))
    # Every field: explicit unknown and absent input; unknown preferences need not block.
    for key in BASE:
        focused.append(h.run(f'explicit unknown: {key}', dict(BASE, **{key: 'unknown'})))
        data = dict(BASE)
        data.pop(key)
        focused.append(h.run(f'missing input: {key}', data))
    # Deliberately conflicting supplied off-path answers cannot override an early exit.
    for name, change in [('off-path risk after no symptoms', {'symptoms': 'no', 'eyes': 'yes'}),
                         ('off-path diagnosis after age unknown', {'age': 'unknown', 'diagnosed': 'no'}),
                         ('off-path risk after pregnancy unknown', {'pregnant': 'unknown', 'nose': 'unhealed'})]:
        focused.append(h.run(name, dict(BASE, **change)))
    # Exhaustive finite screening submodel: 2025 combinations, NOT all program inputs.
    screen_count = 0
    for values in itertools.product(('yes', 'no', 'unknown'),
            ('fp', 'az', 'both', 'neither', 'unknown'),
            ('unhealed', 'recent', 'both', 'neither', 'unknown'),
            ('yes', 'no', 'unknown'), ('yes', 'no', 'unknown'), ('yes', 'no', 'unknown')):
        data = dict(BASE, **dict(zip(('pregnant', 'allergy', 'nose', 'eyes', 'interacting-meds', 'sedative'), values)))
        h.run('exhaustive screening', data)
        screen_count += 1
    pref_count = 0
    for values in itertools.product(('fp', 'az', 'neither'), ('yes', 'no', 'unknown'),
                                    ('fast', 'drowsiness', 'both', 'neither', 'unknown')):
        data = dict(BASE, **dict(zip(('allergy', 'steroid', 'priority'), values)))
        h.run('exhaustive preferences', data)
        pref_count += 1
    all_checks = {(key, trigger, effect, drug) for key, trigger, effect, drug, source in h.checks}
    assert h.knowledge == all_checks, ('uncovered label knowledge', all_checks - h.knowledge)
    cli = interactive_checks()
    all_rules = {r.name for r in h.env.rules()}
    report = dict(version='2.2-patient-output-optional-debug',
        scope='Implementation verification only; finite submodels are exhaustive, not every possible input combination.',
        focused_count=len(focused), focused_cases=focused,
        exhaustive_screening_combinations=screen_count, exhaustive_preference_combinations=pref_count,
        clinical_engine_checks=h.count, interactive_count=len(cli), interactive_process_runs=2*len(cli), interactive_cases=cli,
        label_knowledge_items_covered=len(h.knowledge), label_knowledge_items_total=len(all_checks),
        rules_observed_in_batch=sorted(h.rules), rules_not_observed_in_batch=sorted(all_rules - h.rules),
        total_rules=len(all_rules), passed=True)
    (ROOT / 'verification_results.json').write_text(json.dumps(report, indent=2) + '\n')
    print(f'PASS: {len(focused)} focused + {screen_count} screening + {pref_count} preference combinations; {len(cli)} interactive checks.')
    print(f'Label knowledge: {len(h.knowledge)}/{len(all_checks)}; batch rules observed: {len(h.rules)}/{len(all_rules)}.')
    print('Rules not observed in batch (interactive rules tested separately):', ', '.join(sorted(all_rules - h.rules)))
    # Release the final agenda/facts before disposing the repeatedly reused environment.
    h.env.eval('(unwatch all)')
    h.env.reset()
    h.env.clear()


if __name__ == '__main__':
    main()
