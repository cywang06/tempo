#!/usr/bin/env python3
"""One managed installation per QA identity. Planning never changes registrations or apps."""
import json,pathlib,sys
mode=sys.argv[1] if len(sys.argv)>1 else '--qa'
home=pathlib.Path.home(); base=home/'Library/Caches/Tempo Managed QA.noindex'
if mode in ('--qa','--hub-qa','--tabs-qa','--release-qa'):
 plan=dict(variant='widget-qa',bundle_id='local.tempo.hubtabsqa',display_name='Tempo Widget QA',scheme='tempo-hub-tabs-qa',group_suffix='tempo.widgets.hubtabsqa',flags='WIDGET_INLINE_ACTIONS WIDGET_QA WIDGET_HUB_QA WIDGET_HUB_TABS_QA',destination=str(base/'Tempo Widget QA.app'),storage_name='Tempo Hub Tabs QA')
elif mode=='--tabs-experiment':
 plan=dict(variant='widget-experiment',bundle_id='local.tempo.tabexperiment',display_name='Tempo Widget Experiment QA',scheme='tempo-tabs-experiment',group_suffix='tempo.widgets.tabexperiment',flags='WIDGET_QA WIDGET_HUB_QA WIDGET_TAB_EXPERIMENT',destination=str(base/'Experiments/Tempo Widget Experiment QA.app'),storage_name='Tempo Tabs Experiment')
elif mode=='--release':
 plan=dict(variant='widget-release',bundle_id='local.tempo.today',display_name='Tempo',scheme='tempo',group_suffix='tempo.widgets',flags='WIDGET_INLINE_ACTIONS',destination='',storage_name='Tempo')
else: raise SystemExit('Unknown build mode: '+mode)
plan['configuration'] = 'Release' if mode in ('--release', '--release-qa') else 'Debug'
if '--check-running' in sys.argv:
 import subprocess
 targets=[]
 for line in subprocess.check_output(['ps','-axo','pid=,command='],text=True).splitlines():
  parts=line.strip().split(None,1)
  if len(parts)!=2:continue
  command=parts[1]
  managed=plan['destination']+'/Contents/MacOS/Tempo'
  legacy=str(home/'Library/Caches/Tempo Widget Builds.noindex/tabs-qa.')
  if (plan['destination'] and (command==managed or command.startswith(managed+' '))) or (mode!='--tabs-experiment' and mode!='--release' and command.startswith(legacy) and '/Tempo.app/Contents/MacOS/Tempo' in command and '/PlugIns/' not in command):
   targets.append(parts[0])
 if targets: raise SystemExit('Quit the known Widget QA host normally before updating (PID '+', '.join(targets)+').')
 raise SystemExit(0)
elif '--shell' in sys.argv:
 import shlex
 for key,value in plan.items(): print('qa_'+key+'='+shlex.quote(value))
else: print(json.dumps(plan,indent=2))
