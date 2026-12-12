Six synthetic demonstration cases, not real patient records.
Each _answers.txt contains the exact responses in prompt order.
Each _transcript.txt contains those answers followed by the actual program output.
At a native CLIPS prompt, load rhinitis.clp, reset, run, then enter each answer on a new line.
Reset before starting each new case. Q11/Q12 are skipped when irrelevant; Q13 is deleted.
The first case displays both products, with FP as the discussion priority; it does not exclude AZ.
The second case retains AZ because of the steroid preference, not because FP is medically contraindicated.
For a Python replay from the rhinitis_clips directory:
  python run.py < demonstration_cases/01_avoid_sleepiness_answers.txt
