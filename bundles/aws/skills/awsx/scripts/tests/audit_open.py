#!/usr/bin/env python3
"""Run awsx under an audit hook that records every file it opens or lists below $HOME/.aws.

Usage: audit_open.py LOG CLI [ARGS...]
Each violation is appended to LOG as `<event> <path>`; an empty LOG proves awsx never touched
the AWS CLI's config, token cache or credentials. The exit code is awsx's.
"""
import os
import runpy
import sys

log_path, cli = sys.argv[1], sys.argv[2]
aws_dir = os.path.realpath(os.path.join(os.path.expanduser("~"), ".aws"))
EVENTS = ("open", "os.listdir", "os.scandir", "os.chdir", "shutil.copyfile", "os.rename")


def hook(event, args):
    if event not in EVENTS or not args:
        return
    p = args[0]
    if isinstance(p, int) or p is None:
        return
    try:
        rp = os.path.realpath(os.fsdecode(p))
    except (TypeError, ValueError):
        return
    if rp == aws_dir or rp.startswith(aws_dir + os.sep):
        with open(log_path, "a") as fh:  # the log is outside ~/.aws: no recursion
            fh.write("%s %s\n" % (event, rp))


sys.addaudithook(hook)
sys.argv = [cli] + sys.argv[3:]
runpy.run_path(cli, run_name="__main__")
