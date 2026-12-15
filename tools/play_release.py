"""Sube y publica versiones de MotoVerse en Google Play (API oficial de Google
Play Developer). Lo usan los flujos de GitHub Actions que lanza el panel de
administración.

  python play_release.py upload  --aab app.aab --package com.rodada.rodada
  python play_release.py draft   --track alpha --code 5 --name 1.2.0 --notes "..."
  python play_release.py publish --track alpha --code 5 --package com.rodada.rodada

La cuenta de servicio va en la variable PLAY_SERVICE_ACCOUNT_JSON (secreto de
GitHub). El identificador de la edición abierta se guarda en .play_edit entre
«upload» y «draft».
"""

import argparse
import json
import os
import sys

from google.oauth2 import service_account
from googleapiclient.discovery import build
from googleapiclient.errors import HttpError
from googleapiclient.http import MediaFileUpload

EDIT_FILE = '.play_edit'


def service():
    raw = os.environ.get('PLAY_SERVICE_ACCOUNT_JSON')
    if not raw:
        sys.exit('Falta el secreto PLAY_SERVICE_ACCOUNT_JSON en GitHub.')
    creds = service_account.Credentials.from_service_account_info(
        json.loads(raw),
        scopes=['https://www.googleapis.com/auth/androidpublisher'],
    )
    return build('androidpublisher', 'v3', credentials=creds, cache_discovery=False)


def explain(e: HttpError) -> str:
    try:
        msg = json.loads(e.content)['error']['message']
    except Exception:
        msg = str(e)
    hints = {
        'Package not found': 'La app aún no existe en Play Console o la cuenta de servicio no tiene permiso sobre ella.',
        'APK specifies a version code that has already been used': 'Ese versionCode ya se usó: pon uno mayor.',
        'Version code': 'Revisa el versionCode: tiene que ser mayor que el último subido.',
        'draft app': 'La app todavía es un borrador en Play Console: la primera versión hay que publicarla a mano.',
        'The caller does not have permission': 'La cuenta de servicio no tiene permiso en Play Console (Usuarios y permisos).',
    }
    for k, v in hints.items():
        if k.lower() in msg.lower():
            return f'{msg}\n→ {v}'
    return msg


def cmd_upload(a):
    s = service().edits()
    edit = s.insert(packageName=a.package, body={}).execute()
    media = MediaFileUpload(a.aab, mimetype='application/octet-stream', resumable=True)
    bundle = s.bundles().upload(packageName=a.package, editId=edit['id'], media_body=media).execute()
    with open(EDIT_FILE, 'w') as f:
        json.dump({'edit': edit['id'], 'code': bundle['versionCode']}, f)
    print(f"Subido: versionCode {bundle['versionCode']} (edición {edit['id']})")


def cmd_draft(a):
    with open(EDIT_FILE) as f:
        st = json.load(f)
    if int(st['code']) != int(a.code):
        sys.exit(f"El AAB subido tiene versionCode {st['code']}, no {a.code}.")
    s = service().edits()
    s.tracks().update(
        packageName=a.package,
        editId=st['edit'],
        track=a.track,
        body={
            'track': a.track,
            'releases': [{
                'name': f'{a.name} ({a.code})',
                'versionCodes': [str(a.code)],
                'status': 'draft',
                'releaseNotes': [{'language': 'es-ES', 'text': a.notes[:500]}],
            }],
        },
    ).execute()
    s.commit(packageName=a.package, editId=st['edit']).execute()
    os.remove(EDIT_FILE)
    print(f'Borrador listo en la pista «{a.track}» con las notas de la versión.')


def cmd_publish(a):
    s = service().edits()
    edit = s.insert(packageName=a.package, body={}).execute()
    track = s.tracks().get(packageName=a.package, editId=edit['id'], track=a.track).execute()
    releases = track.get('releases', [])
    found = False
    for r in releases:
        if str(a.code) in r.get('versionCodes', []):
            if r.get('status') != 'draft':
                sys.exit(f"La versión {a.code} ya está en estado «{r.get('status')}».")
            r['status'] = 'completed'
            found = True
    if not found:
        sys.exit(f'No hay ningún borrador con versionCode {a.code} en la pista «{a.track}».')
    # Solo se deja la versión nueva y las que ya estaban publicadas.
    track['releases'] = [r for r in releases if r.get('status') != 'draft']
    s.tracks().update(packageName=a.package, editId=edit['id'], track=a.track, body=track).execute()
    s.commit(packageName=a.package, editId=edit['id']).execute()
    print(f'Versión {a.code} enviada a revisión en la pista «{a.track}». Google la publicará cuando la apruebe.')


def main():
    p = argparse.ArgumentParser()
    p.add_argument('command', choices=['upload', 'draft', 'publish'])
    p.add_argument('--package', default='com.rodada.rodada')
    p.add_argument('--aab')
    p.add_argument('--track', default='alpha')
    p.add_argument('--code')
    p.add_argument('--name', default='')
    p.add_argument('--notes', default='')
    a = p.parse_args()
    try:
        {'upload': cmd_upload, 'draft': cmd_draft, 'publish': cmd_publish}[a.command](a)
    except HttpError as e:
        sys.exit('Google Play: ' + explain(e))


if __name__ == '__main__':
    main()
