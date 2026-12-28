#!/usr/bin/python
# Checks each app's dictionary, with the additions of the built plugin, for
# terms that AppleScript can't tell apart: one name with two codes, or one code
# with two names. Only clashes that involve the suites of Terminology/ are
# reported; the apps' own dictionaries have a few among themselves. Run after
# build.sh, on a Mac with the apps in /Applications.
import glob, os, subprocess, sys
import xml.etree.ElementTree as ET

here = os.path.dirname(os.path.abspath(__file__))
ours = set()
for path in glob.glob(os.path.join(here, '..', 'Terminology', '*.sdef')):
    for line in open(path):
        if '<suite ' in line:
            ours.add(line.split('name="')[1].split('"')[0])

def involves_ours(found):
    return any(w.split(':')[0] in ours for places in found.values() for w in places)

def suites(path):
    return list(ET.fromstring(subprocess.check_output(['xmllint', '--xinclude', '--nonet', path])).iter('suite'))

def check(app):
    names, codes, problems = {}, {}, []
    whole = (suites('/Applications/%s.app/Contents/Resources/%s.sdef' % (app, app)) +
             suites(os.path.join(here, '..', 'build', 'iWorkScripting.bundle', 'Contents', 'Resources',
                                 app + '.bundle', 'Contents', 'Resources', app + '.sdef')))
    def add(kind, name, code, where):
        if not name or not code:
            return
        if kind != 'command' and len(code) != 4:
            problems.append('%s "%s" has a code that isn\'t four characters: \'%s\'' % (kind, name, code))
        # Classes, properties and enumerators share one table of names;
        # commands have their own.
        table = 'command' if kind == 'command' else 'term'
        names.setdefault((table, name), {}).setdefault(code, []).append(where)
        group = kind if kind in ('command', 'enumerator') else 'term'
        codes.setdefault((group, code), {}).setdefault(name, []).append(where)
    for suite in whole:
        for element in suite:
            where = suite.get('name')
            if element.tag in ('class', 'record-type', 'value-type', 'enumeration'):
                if element.tag != 'enumeration':
                    add('class', element.get('name'), element.get('code'), where)
            if element.tag == 'command':
                add('command', element.get('name'), element.get('code'), where)
            owner = element.get('name') or element.get('extends')
            for child in element:
                if child.tag == 'property':
                    add('property', child.get('name'), child.get('code'), '%s: %s' % (where, owner))
                elif child.tag == 'enumerator':
                    add('enumerator', child.get('name'), child.get('code'), '%s: %s' % (where, owner))
    for (table, name), found in sorted(names.items()):
        if len(found) > 1 and involves_ours(found):
            problems.append('"%s" has %d codes: %s' % (name, len(found), '; '.join('\'%s\' in %s' % (c, ', '.join(sorted(set(w)))) for c, w in sorted(found.items()))))
    for (group, code), found in sorted(codes.items()):
        if len(found) > 1 and not involves_ours(found):
            continue
        if len(found) > 1 and group != 'term':
            problems.append('\'%s\' has %d names: %s' % (code, len(found), ', '.join(sorted(found))))
        elif len(found) > 1:
            problems.append('\'%s\' has %d names: %s' % (code, len(found), '; '.join('"%s" in %s' % (n, ', '.join(sorted(set(w)))) for n, w in sorted(found.items()))))
    return problems

failed = False
for app in sys.argv[1:] or ['Keynote', 'Numbers', 'Pages']:
    problems = check(app)
    print '%s: %s' % (app, 'OK' if not problems else '%d problems' % len(problems))
    for problem in problems:
        print '    ' + problem
    failed = failed or bool(problems)
sys.exit(1 if failed else 0)
