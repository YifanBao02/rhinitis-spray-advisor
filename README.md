# CLIPS-Based OTC Nasal Spray Selection

A project that helps adults compare **Flonase Allergy Relief** and **Astepro Allergy** before purchase. The system checks reported product precautions and uses patient preferences to explain which of the two sprays remain options or when more information or professional advice is needed.

All medication-selection reasoning runs in **CLIPS**. Python provides an optional launcher and an automated test harness; no machine-learning model is trained.

## Project scope

The comparison is intended for US adults aged 18 or older who report:

- A previous healthcare-professional diagnosis of allergic rhinitis or hay fever.
- Current bothersome nasal symptoms.
- No current medicine for nasal allergies, including tablets or nasal sprays.

The interview checks pregnancy or breastfeeding, product or ingredient allergy, nasal history, eye history, and selected other medicines. It then considers willingness to use a steroid and preferences for faster relief or avoiding sleepiness. Questions are skipped when they are irrelevant to the active path.

The project covers initial selection between two products. Diagnosis, emergency triage, dosing, combinations, treatment switching, and follow-up are outside its scope.

## Files

| File or directory | Purpose |
| --- | --- |
| [`rhinitis.clp`](rhinitis.clp) | CLIPS fact templates, knowledge entries, inference rules, interview, and output. |
| [`run.py`](run.py) | Optional Python launcher using clipspy. |
| [`requirements.txt`](requirements.txt) | Pinned Python dependency: `clipspy==1.0.6`. |
| [`test_rules.py`](test_rules.py) | Synthetic case generation, expected-outcome comparisons, coverage checks, and interaction tests. |
| [`verification_results.json`](verification_results.json) | Focused-case results, interaction results, and aggregate verification statistics. |
| [`demonstration_cases/`](demonstration_cases/) | Six synthetic examples with answer files and captured transcripts. |
| [`demo_output.txt`](demo_output.txt) | Saved output from the built-in synthetic example. |
| [`demo.bat`](demo.bat) | CLIPS batch script for the same example; this is not a Windows shell script. |

## Run with CLIPS

Python is not required for the native CLIPS interface. Start CLIPS with this project directory as the working directory, then enter:

```clips
(load "rhinitis.clp")
(reset)
(run)
```

Answer using one of the lower-case choices displayed in each question. Enter `unknown` when unsure. Age must be a nonnegative whole number or `unknown`.

For another person or a new interview, run `(reset)` followed by `(run)`. Each session represents one person.

To run the built-in example instead of answering questions:

```clips
(load "rhinitis.clp")
(demo)
(run)
```

Alternatively, use `(batch* "demo.bat")`. The example represents a 28-year-old who passes screening, would consider a steroid, and prioritizes avoiding sleepiness. Both products remain available, with Flonase as the primary discussion option.

## Run with Python

The recorded verification environment used **Python 3.9.6** and **clipspy 1.0.6**.

From the directory containing `run.py`, create and activate a virtual environment. On macOS or Linux:

```bash
python3 -m venv .venv
source .venv/bin/activate
python -m pip install -r requirements.txt
```

On Windows Command Prompt, use:

```bat
py -m venv .venv
.venv\Scripts\activate
python -m pip install -r requirements.txt
```

Start an interview:

```bash
python run.py
```

Run the built-in example:

```bash
python run.py --demo
```

The default output contains patient-facing advice only. To append internal result codes, findings, and source identifiers:

```bash
python run.py --debug
python run.py --demo --debug
```

In native CLIPS, enable the same diagnostics after resetting and before running:

```clips
(reset)
(bind ?*debug-output* TRUE)
(run)
```

Debug mode changes the displayed information, not the selection decision.

## How the system reasons

The workflow has four phases:

```text
collect -> screening -> preferences -> done
```

Patient answers are stored as `answer` facts. Label knowledge is stored as `check` facts. Matching rules derive `finding` facts, eligibility rules create `candidate` facts, and decision rules produce one `result`.

- **Scope and completeness:** Out-of-scope users receive an explanation. Missing or unknown required screening information prompts clarification.
- **Product allergy:** A reported allergy excludes the affected product.
- **Professional review:** An applicable review condition pauses the entire comparison under project policy. This does not mean both products are medically contraindicated.
- **Preferences:** Declining a steroid removes Flonase. When both products remain, the rules consider faster relief, avoidance of sleepiness, and steroid acceptance. Conflicting or uncertain priorities can produce an unranked comparison.
- **Explanation:** Patient output names the products and gives the next step, reasons, and relevant warnings. Internal facts remain available for verification.

Candidates require explicit acceptable screening answers. The system does not interpret missing information as a negative response. An explicit unknown preference may permit comparison, whereas missing required screening information blocks selection.

## Testing

After installing the Python dependency, run:

```bash
python test_rules.py
```

The script runs CLIPS for each engine case, compares the result with an expected decision, and regenerates `verification_results.json`. It also launches the actual interview to check question routing and output.

### Synthetic test generation

Tests start from a baseline case: age 28, previous diagnosis, current symptoms, no current allergy treatment, negative screening responses, no reported product allergy, steroid accepted, and neither preference priority. Cases are generated deterministically by replacing or removing baseline values.

| Test set | Construction | Recorded result |
| --- | --- | --- |
| Focused engine cases | 26 fixed scenarios, 24 unknown/missing-field checks, and 3 off-path conflict checks. | 53/53 passed |
| Screening combinations | Pregnancy/breastfeeding (3) x product allergy (5) x nasal history (5) x eye history (3) x listed medicines (3) x sedating medicines (3). Other inputs are fixed. | 2,025/2,025 passed |
| Preference combinations | Product allergy (3) x steroid acceptance (3) x priority (5), with other screening inputs fixed to pass. | 45/45 passed |
| **Total engine case executions** | Sum of the three engine test sets. | **2,123/2,123 passed** |
| Command-line scenarios | 14 scenarios, each run in patient-only and debug modes: 28 subprocess runs. | 14/14 scenarios passed |

The sets can overlap; 2,123 is an execution count, not a count of distinct patients. The tests are deterministic and do not use random sampling or a training/test split.

### What is checked

Each engine case checks the decision code, remaining products, and primary discussion option. Expected outcomes come from fixed examples or a separately coded Python decision table implementing the same specification.

Additional assertions check that:

- Exactly one result is produced and the session reaches `done`.
- Excluded products are not offered.
- Refusing a steroid removes Flonase.
- Clarification results contain no product options.
- Scope exits and professional-review results do not retain ordinary candidates.
- Inference terminates before the 300-rule-firing limit.

Interaction scenarios check early exits, skipped preference questions, invalid-input reprompting, and consistent advice across output modes. Patient-only output must omit the internal diagnostics.

### Knowledge and rule coverage

| Coverage target | Recorded coverage |
| --- | --- |
| Declarative label-knowledge entries | 12/12 produced their corresponding findings |
| Executable CLIPS rules observed in batch | 27/30 |
| Additional interactive rules | 3/3 exercised through command-line scenarios |

Knowledge entries and executable rules are different counts: one general rule applies multiple label entries. The three interactive rules collect initial answers and ask the two preference questions, so they are checked through the interview rather than batch execution.

The screening and preference enumerations are exhaustive only within their stated submodels. The expected-outcome table shares the project's specification, so passing these checks does not rule out a shared specification error. Independent clinical review and patient usability evaluation have not been performed.

## Knowledge sources

The CLIPS source records a knowledge-review date of **December 9, 2026** and uses the following identifiers:

| Code | Source |
| --- | --- |
| L1 | [Flonase Allergy Relief Drug Facts, DailyMed](https://dailymed.nlm.nih.gov/dailymed/drugInfo.cfm?setid=b6134ba0-b70a-4eac-9a82-cef64b242c1d), updated December 19, 2024. |
| L2 | [Astepro Allergy Drug Facts, DailyMed](https://dailymed.nlm.nih.gov/dailymed/drugInfo.cfm?setid=e0640846-19a6-7f79-e053-2995a90a8176), updated November 16, 2026. |
| G1 | [ARIA-EAACI 2024-2025 revision, Part I: Intranasal Treatments](https://doi.org/10.1111/all.70131), sections 5.2.1 and 5.3.2. |
| P | Project policy, including adult scope, review pauses, handling of unknown answers, and preference ranking. |

Combined identifiers, such as `L2-P`, distinguish a source statement from the policy used to operationalize it. Labels and guidelines should be checked again before updating the rules.

## Intended use

This is an educational prototype for explaining and verifying a bounded medication-selection process. A suggested option has passed only the checks implemented here; users must still read the full product labeling and obtain professional advice when needed.
