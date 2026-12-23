#import "Bridge.h"
#include <libtorrent/session.hpp>
#include <libtorrent/load_torrent.hpp>
#include <libtorrent/magnet_uri.hpp>
#include <libtorrent/write_resume_data.hpp>
#include <libtorrent/read_resume_data.hpp>
#include <libtorrent/torrent_status.hpp>
#include <map>
#include <set>
#include <libtorrent/alert_types.hpp>
static int readAheadBytes=4194304;
void readAheadMB(int mb){readAheadBytes=std::clamp(mb,2,32)*1048576;}
static std::set<std::string> streaming;
static std::unique_ptr<lt::session> engine;
static std::map<std::string,lt::torrent_handle> jobs;
static NSString *str(std::string const &v){return [NSString stringWithUTF8String:v.c_str()] ?: @"Unknown";}
void bandwidth(int down,int up){
    lt::settings_pack p;
    p.set_int(lt::settings_pack::alert_mask,unsigned(lt::alert_category::storage | lt::alert_category::error));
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
    return startPack(key,source,folder,resume,paused,selection<0 ? @[] : @[@(selection)],NO);
}
NSString *startPack(NSString *key,NSString *source,NSString *folder,NSString *resume,BOOL paused,NSArray<NSNumber *> *indices,BOOL temporary){
    try {
        lt::add_torrent_params p;
        NSData *data=[NSData dataWithContentsOfFile:resume];
        if(data) p=lt::read_resume_data({(char const*)data.bytes,(long)data.length});
        else if([source hasPrefix:@"magnet:"]) p=lt::parse_magnet_uri(source.UTF8String);
        else p=lt::load_torrent_file(source.fileSystemRepresentation);
        p.save_path=folder.fileSystemRepresentation;
        if(indices.count){
            p.flags |= lt::torrent_flags::default_dont_download;
            p.file_priorities.clear();
            for(NSNumber *value in indices){
                int n=value.intValue;
                if(n<0 || n>100000)return @"Invalid file index";
                if(p.file_priorities.size()<=size_t(n))p.file_priorities.resize(n+1,lt::dont_download);
                p.file_priorities[n]=lt::default_priority;
            }
        }
        if(temporary)p.flags |= lt::torrent_flags::upload_mode;
        p.flags &= ~lt::torrent_flags::auto_managed;
        p.flags |= lt::torrent_flags::duplicate_is_error;
        if(paused) p.flags |= lt::torrent_flags::paused;
        else p.flags &= ~lt::torrent_flags::paused;
        auto h=engine->add_torrent(std::move(p));
        jobs[key.UTF8String]=h;
        if(temporary)streaming.insert(key.UTF8String);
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
        NSMutableDictionary *video=[NSMutableDictionary dictionary];
        NSMutableArray *files=[NSMutableArray array];
        auto progress=h.file_progress(lt::torrent_handle::piece_granularity);
        NSMutableDictionary *verified=[NSMutableDictionary dictionary];
        auto hashes=h.info_hashes();
        static constexpr char hex[]="0123456789abcdef";
        auto encode=[](auto hash){
            std::string result;
            for(int i=0;i<hash.size();i++){
                auto b=static_cast<unsigned char>(hash.data()[i]);
                result+=hex[b>>4];
                result+=hex[b&15];
            }
            return str(result);
        };
        NSString *hash=hashes.has_v1()?encode(hashes.v1):encode(hashes.v2);
        if(auto ti=h.torrent_file()){
            auto const &fs=ti->files();
            auto priorities=h.get_file_priorities();
            for(auto i:fs.file_range())if(!fs.pad_file_at(i) && (size_t(int(i))>=priorities.size() || priorities[int(i)]!=lt::dont_download)){
                NSString *path=str(fs.file_path(i));
                [files addObject:path];
                if(size_t(int(i))<progress.size())verified[path]=@(progress[int(i)]);
                video[path]=@[@(int(i)),@(fs.file_size(i))];
            }
        }
        return @{@"hash":hash,@"verified":verified,@"name":str(s.name),@"files":files,@"video":video,@"done":@(s.total_wanted_done),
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
NSString *keepVideo(NSString *key,int index,NSString *folder){
    try {
        auto h=jobs.at(key.UTF8String);
        auto ti=h.torrent_file();
        if(!streaming.count(key.UTF8String) || !ti || index<0 || index>=ti->num_files())return @"Video unavailable";
        // Full file priorities replace the temporary read-ahead window.
        std::vector<lt::download_priority_t> files(ti->num_files(),lt::dont_download);
        files[index]=lt::default_priority;
        h.prioritize_files(files);
        auto const &fs=ti->files();
        auto f=lt::file_index_t{index};
        auto start=fs.file_offset(f);
        std::vector<lt::download_priority_t> pieces(ti->num_pieces(),lt::dont_download);
        for(auto n=start/fs.piece_length();n<=(start+fs.file_size(f)-1)/fs.piece_length();++n)
            pieces[n]=lt::default_priority;
        h.prioritize_pieces(pieces);
        h.unset_flags(lt::torrent_flags::upload_mode);
        h.move_storage(folder.fileSystemRepresentation,lt::move_flags_t::fail_if_exist);
        return @"";
    }catch(std::exception const &e){return str(e.what());}
}
NSString *moveResult(NSString *key){
    auto it=jobs.find(key.UTF8String);
    if(it==jobs.end())return @"Transfer was removed";
    std::vector<lt::alert*> alerts;
    engine->pop_alerts(&alerts);
    for(auto a:alerts){
        if(auto moved=lt::alert_cast<lt::storage_moved_alert>(a);moved && moved->handle==it->second){
            streaming.erase(key.UTF8String);
            return @"";
        }
        if(auto failed=lt::alert_cast<lt::storage_moved_failed_alert>(a);failed && failed->handle==it->second)
            return str(failed->error.message());
    }
    return @"pending";
}
void forgetTask(NSString *key){
    streaming.erase(key.UTF8String);
    auto it=jobs.find(key.UTF8String);
    if(it!=jobs.end()){engine->remove_torrent(it->second);jobs.erase(it);}
}
void shutdownEngine(){jobs.clear();streaming.clear();engine.reset();}

// Called on the same main queue as pollTask and forgetTask. An empty
// buffer means the requested range is still waiting for verified pieces.
NSData *videoChunk(NSString *key,int index,int64_t offset,int count) {
    try {
        auto h=jobs.at(key.UTF8String);
        auto ti=h.torrent_file();
        if(!ti || index<0 || index>=ti->num_files() || offset<0 || count<=0)return nil;
        auto const &fs=ti->files();
        lt::file_index_t file{index};
        if(offset>=fs.file_size(file) || h.file_priority(file)==lt::dont_download)return nil;
        auto absolute=fs.file_offset(file)+offset;
        int piece=int(absolute/fs.piece_length());
        int last=int((fs.file_offset(file)+fs.file_size(file)-1)/fs.piece_length());
        auto status=h.status(lt::torrent_handle::query_pieces | lt::torrent_handle::query_save_path);
        auto present=[&](int n){
            return status.is_seeding || (n<status.pieces.size() && status.pieces[lt::piece_index_t{n}]);
        };
        // Temporary sessions fetch metadata first, then only player ranges
        // plus a small lookahead. Persistent transfers keep normal priorities.
        if(status.flags & lt::torrent_flags::upload_mode && streaming.count(key.UTF8String)){
            std::vector<lt::download_priority_t> priorities(ti->num_pieces(),lt::dont_download);
            int ahead=std::max(2,readAheadBytes/fs.piece_length());
            for(int n=piece;n<=std::min(last,piece+ahead);++n)priorities[n]=lt::default_priority;
            priorities[last]=lt::default_priority;
            h.prioritize_pieces(priorities);
            h.unset_flags(lt::torrent_flags::upload_mode);
        }
        if(streaming.count(key.UTF8String) && (!present(piece) ||
           (piece+1<=last && !present(piece+1)))){
            if(!(status.flags & lt::torrent_flags::upload_mode)){
                int ahead=std::max(2,readAheadBytes/fs.piece_length());
                std::vector<std::pair<lt::piece_index_t,lt::download_priority_t>> range;
                for(int n=piece;n<=std::min(last,piece+ahead);++n)
                    range.emplace_back(lt::piece_index_t{n},lt::default_priority);
                h.prioritize_pieces(range);
            }
        }
        if(!present(piece)){
            if(!(status.flags & lt::torrent_flags::paused)){
                for(int n=piece;n<=std::min(last,piece+5);++n)
                    if(!present(n))h.set_piece_deadline(lt::piece_index_t{n},(n-piece)*250);
            }
            return [NSData data];
        }
        int64_t end=std::min<int64_t>(fs.file_size(file)-offset,std::min(count,262144));
        int64_t available=fs.piece_length()-absolute%fs.piece_length();
        while(available<end && piece<last && present(piece+1)){
            ++piece;
            available+=fs.piece_length();
        }
        NSString *root=[str(status.save_path) stringByResolvingSymlinksInPath];
        NSString *path=[[root stringByAppendingPathComponent:str(fs.file_path(file))] stringByResolvingSymlinksInPath];
        if(![path hasPrefix:[root stringByAppendingString:@"/"]])return nil;
        NSFileHandle *handle=[NSFileHandle fileHandleForReadingAtPath:path];
        if(!handle)return [NSData data];
        if(![handle seekToOffset:offset error:nil])return nil;
        NSData *bytes=[handle readDataUpToLength:std::min(end,available) error:nil];
        [handle closeFile];
        return bytes;
    } catch(...) {return nil;}
}
