"""Thin launcher: all inference and interview logic are in rhinitis.clp.
python run.py          # interactive
python run.py --demo   # synthetic example
"""
import argparse
from pathlib import Path
import clips

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--demo', action='store_true')
    parser.add_argument('--debug', action='store_true', help='Show internal project diagnostics after patient advice')
    args = parser.parse_args()
    env = clips.Environment()
    env.load(str(Path(__file__).with_name('rhinitis.clp')))
    if args.demo:
        env.eval('(demo)')
    else:
        env.reset()
    if args.debug:
        env.eval('(bind ?*debug-output* TRUE)')
    env.run()

if __name__ == '__main__':
    main()
