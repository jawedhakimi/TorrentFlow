import libtorrent as lt, time, pathlib, os, subprocess, tempfile
binary=os.path.abspath('build/test')
with tempfile.TemporaryDirectory() as d:
 os.chdir(d)
 os.mkdir('out')
 os.mkdir('pack')
 pathlib.Path('pack/first.bin').write_bytes(os.urandom(1048576))
 second=pathlib.Path('pack/second.bin')
 second.write_bytes(os.urandom(1048576))
 src=pathlib.Path('pack/sample.bin')
 src.write_bytes(os.urandom(1048576))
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
 assert second.read_bytes()==pathlib.Path('out/pack/second.bin').read_bytes()
 assert src.read_bytes()==pathlib.Path('out/pack/sample.bin').read_bytes()
 assert not pathlib.Path('out/pack/first.bin').exists()
 print('Verified 2 MiB season selection')
