import libtorrent as lt, time, pathlib, os, subprocess, tempfile
binary=os.path.abspath('build/MacOS/session' if os.environ.get('FLOW_SESSION_TEST') else 'build/MacOS/stream')
continuing=os.environ.get('FLOW_CONTINUE_TEST')
if continuing: binary=os.path.abspath('build/MacOS/continuecheck')
with tempfile.TemporaryDirectory() as d:
 os.chdir(d)
 os.mkdir('out')
 os.mkdir('pack')
 pathlib.Path('pack/first.bin').write_bytes(os.urandom(1048576))
 src=pathlib.Path('pack/sample.'+os.environ.get('FLOW_FORMAT','mp4'))
 subprocess.run(['/opt/homebrew/bin/ffmpeg','-v','error','-f','lavfi','-i','testsrc2=size=640x360:rate=25','-t','22' if continuing else '40','-c:v','libx264','-preset','ultrafast','-movflags','+faststart',str(src)],check=True)
 if continuing:
  src.rename('pack/show.S01E01.mp4')
  pathlib.Path('pack/show.S01E02.mp4').write_bytes(pathlib.Path('pack/show.S01E01.mp4').read_bytes())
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
 args=[binary,lt.make_magnet_uri(h)]
 if continuing:
  files=h.torrent_file().files()
  args.append(str(next(i for i in range(files.num_files()) if 'S01E02' in files.file_path(i))))
  pathlib.Path('next.mp4').write_bytes(pathlib.Path("pack/show.S01E02.mp4").read_bytes())
  next_files=lt.file_storage()
  lt.add_files(next_files,'next.mp4')
  next_torrent=lt.create_torrent(next_files)
  lt.set_piece_hashes(next_torrent,'.')
  next_seed=ses.add_torrent(dict(ti=lt.torrent_info(next_torrent.generate()),save_path=d))
  args.append(lt.make_magnet_uri(next_seed))
 subprocess.run(args,check=True)
 if os.environ.get('FLOW_KEEP_TEST'):
  assert src.read_bytes()==pathlib.Path('out/pack/'+src.name).read_bytes()
  print("Saved video matches seed byte for byte")
