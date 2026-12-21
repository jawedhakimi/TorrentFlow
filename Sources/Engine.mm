#import "Bridge.h"
#include <libtorrent/session.hpp>
#include <libtorrent/load_torrent.hpp>
#include <libtorrent/magnet_uri.hpp>
#include <libtorrent/write_resume_data.hpp>
#include <libtorrent/read_resume_data.hpp>
#include <libtorrent/torrent_status.hpp>
#include <map>
static std::unique_ptr<lt::session> engine;
static std::map<std::string,lt::torrent_handle> jobs;
static NSString *str(std::string const &v){return [NSString stringWithUTF8String:v.c_str()] ?: @"Unknown";}
void bandwidth(int down,int up){
    lt::settings_pack p;
    p.set_int(lt::settings_pack::download_rate_limit,down);
    p.set_int(lt::settings_pack::upload_rate_limit,up);
    p.set_bool(lt::settings_pack::enable_upnp,false);
    p.set_bool(lt::settings_pack::enable_natpmp,false);
#ifdef LOCAL_TEST
    p.set_str(lt::settings_pack::listen_interfaces,"127.0.0.1:48977");
    p.set_bool(lt::settings_pack::enable_dht,false);
    p.set_bool(lt::settings_pack::enable_lsd,false);
#endif
    if(engine) engine->apply_settings(p);
    else engine=std::make_unique<lt::session>(p);
}
NSString *startTask(NSString *key,NSString *source,NSString *folder,NSString *resume,BOOL paused,int selection){
    try {
        lt::add_torrent_params p;
        NSData *data=[NSData dataWithContentsOfFile:resume];
        if(data) p=lt::read_resume_data({(char const*)data.bytes,(long)data.length});
        else if([source hasPrefix:@"magnet:"]) p=lt::parse_magnet_uri(source.UTF8String);
        else p=lt::load_torrent_file(source.fileSystemRepresentation);
        p.save_path=folder.fileSystemRepresentation;
        if(selection>=0 && selection<=100000){
            p.flags |= lt::torrent_flags::default_dont_download;
            p.file_priorities.assign(selection+1,lt::dont_download);
            p.file_priorities[selection]=lt::default_priority;
        }
        p.flags &= ~lt::torrent_flags::auto_managed;
        p.flags |= lt::torrent_flags::duplicate_is_error;
        if(paused) p.flags |= lt::torrent_flags::paused;
        else p.flags &= ~lt::torrent_flags::paused;
        auto h=engine->add_torrent(std::move(p));
        jobs[key.UTF8String]=h;
#ifdef LOCAL_TEST
        h.connect_peer({boost::asio::ip::make_address("127.0.0.1"),48976});
#endif
        return @"";
    } catch(std::exception const &e){return str(e.what());}
}
void controlTask(NSString *key,BOOL pause,int down,int up,BOOL sequential){
    auto it=jobs.find(key.UTF8String);
    if(it==jobs.end())return;
    auto h=it->second;
    h.set_download_limit(down);
    h.set_upload_limit(up);
    if(sequential)h.set_flags(lt::torrent_flags::sequential_download);
    else h.unset_flags(lt::torrent_flags::sequential_download);
    if(pause)h.pause();else h.resume();
}
NSDictionary<NSString *, id> *pollTask(NSString *key){
    try {
        auto h=jobs.at(key.UTF8String);
        auto s=h.status();
        NSMutableArray *files=[NSMutableArray array];
        if(auto ti=h.torrent_file()){
            auto const &fs=ti->files();
            auto priorities=h.get_file_priorities();
            for(auto i:fs.file_range())if(!fs.pad_file_at(i) && (size_t(int(i))>=priorities.size() || priorities[int(i)]!=lt::dont_download))[files addObject:str(fs.file_path(i))];
        }
        return @{@"name":str(s.name),@"files":files,@"done":@(s.total_wanted_done),
          @"size":@(s.total_wanted),@"down":@(s.download_payload_rate),@"up":@(s.upload_payload_rate),
          @"peers":@(s.num_peers),@"seeds":@(s.num_seeds),@"complete":@(s.is_finished && s.has_metadata && s.total_wanted>0),
          @"checking":@(s.state==lt::torrent_status::checking_files || s.state==lt::torrent_status::checking_resume_data),
          @"error":s.errc?str(s.errc.message()):@""};
    }catch(std::exception const &e){return @{@"error":str(e.what())};}
}
NSString *checkpoint(NSString *key,NSString *path){
    try{
        auto p=jobs.at(key.UTF8String).get_resume_data(lt::torrent_handle::save_info_dict);
        auto b=lt::write_resume_data_buf(p);
        if(![[NSData dataWithBytes:b.data() length:b.size()] writeToFile:path atomically:YES])return @"Cannot save resume data";
        return @"";
    }catch(std::exception const &e){return str(e.what());}
}
void forgetTask(NSString *key){
    auto it=jobs.find(key.UTF8String);
    if(it!=jobs.end()){engine->remove_torrent(it->second);jobs.erase(it);}
}
void shutdownEngine(){jobs.clear();engine.reset();}
