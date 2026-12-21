import libtorrent as lt, time, pathlib, os, subprocess, tempfile
binary=os.path.abspath('build/session' if os.environ.get('FLOW_SESSION_TEST') else 'build/stream')
with tempfile.TemporaryDirectory() as d:
 os.chdir(d)
 os.mkdir('out')
 os.mkdir('pack')
 pathlib.Path('pack/first.bin').write_bytes(os.urandom(1048576))
 src=pathlib.Path('pack/sample.mp4')
 subprocess.run(['/opt/homebrew/bin/ffmpeg','-v','error','-f','lavfi','-i','testsrc2=size=640x360:rate=25','-t','40','-c:v','libx264','-preset','ultrafast','-movflags','+faststart',str(src)],check=True)
 fs=lt.file_storage()
 lt.add_files(fs,'pack')
 t=lt.create_torrent(fs)
 lt.set_piece_hashes(t,'.')
 pathlib.Path('test.torrent').write_bytes(lt.bencode(t.generate()))
 ses=lt.session(dict(listen_interfaces='127.0.0.1:48976',enable_dht=False,enable_lsd=False,enable_upnp=False,enable_natpmp=False))
 h=ses.add_torrent(dict(ti=lt.torrent_info('test.torrent'),save_path=d))
 for i in range(50):
  if h.status().is_seeding: break
  time.sleep(.1)
 assert h.status().is_seeding
 subprocess.run([binary,lt.make_magnet_uri(h)],check=True)
