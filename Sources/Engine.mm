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
static std::set<std::string> streaming, pendingReview, rejected;
static bool safeFiles(lt::file_storage const &files) {
    static NSSet *blocked=[NSSet setWithArray:[@"app exe msi com dll bat cmd scr ps1 vbs vbe js jse jar hta lnk reg sh bash zsh command py pl rb php osascript scpt applescript workflow action pkg mpkg dmg iso img sparseimage zip rar 7z tar gz bz2 xz dylib so kext bundle plugin prefpane webloc url html htm svg desktop shortcut torrent" componentsSeparatedByString:@" "]];
    for(auto i:files.file_range()){
        if(files.file_flags(i) & (lt::file_storage::flag_symlink | lt::file_storage::flag_executable)) return false;
        NSString *path=[NSString stringWithUTF8String:files.file_path(i).c_str()];
        if(!path || path.isAbsolutePath || [path containsString:@"\u202e"] || [path containsString:@"\\"]) return false;
        for(NSString *part in path.pathComponents){
            NSString *clean=[part stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@" ."]];
            if(!clean.length || [blocked containsObject:clean.pathExtension.lowercaseString] || ([part hasPrefix:@"."] && [blocked containsObject:clean.lowercaseString])) return false;
        }
    }
    return true;
}
static NSString *str(std::string const &v);
NSDictionary<NSString *, id> *inspectMediaTorrent(NSString *path){
    try {
        auto p=lt::load_torrent_file(path.fileSystemRepresentation);
        if(!p.ti || !p.ti->info_hashes().has_v1() || !safeFiles(p.ti->files()))return @{};
        auto hash=p.ti->info_hashes().v1;
        NSMutableString *hex=[NSMutableString string];
        for(int i=0;i<20;i++)[hex appendFormat:@"%02x",(unsigned char)hash[i]];
        NSMutableArray *files=[NSMutableArray array];
        auto const &fs=p.ti->files();
        for(auto i:fs.file_range())if(!fs.pad_file_at(i))
            [files addObject:@{@"name":str(fs.file_path(i)),@"index":@(int(i)),@"bytes":@(fs.file_size(i))}];
        return @{@"hash":hex,@"files":files};
    } catch(...) {return @{};}
}
static std::unique_ptr<lt::session> engine;
static std::map<std::string,lt::torrent_handle> jobs;
static NSString *str(std::string const &v){return [NSString stringWithUTF8String:v.c_str()] ?: @"Unknown";}
static std::string deviceName;
static void route(lt::settings_pack &p){
#ifndef LOCAL_TEST
    p.set_str(lt::settings_pack::outgoing_interfaces,deviceName);
    p.set_str(lt::settings_pack::listen_interfaces,deviceName.empty() ? "0.0.0.0:0,[::]:0" : deviceName+":0");
    p.set_bool(lt::settings_pack::enable_lsd,deviceName.empty());
#endif
}
void bindTransfers(NSString *device){
    if(deviceName==device.UTF8String)return;
    deviceName=device.UTF8String;
    if(engine){
        engine->pause();
        lt::settings_pack p;
        route(p);
        engine->apply_settings(p);
        if(deviceName!="pixelBlocked")engine->resume();
    }
}
void bandwidth(int down,int up){
    lt::settings_pack p;
    route(p);
    p.set_int(lt::settings_pack::alert_mask,unsigned(lt::alert_category::storage | lt::alert_category::error));
    p.set_int(lt::settings_pack::download_rate_limit,down);
    p.set_int(lt::settings_pack::upload_rate_limit,up);
    p.set_bool(lt::settings_pack::enable_upnp,false);
    p.set_bool(lt::settings_pack::enable_natpmp,false);
#ifdef LOCAL_TEST
    // Allow the single loopback seed to reconnect after completing a file.
    p.set_int(lt::settings_pack::min_reconnect_time,1);
    p.set_str(lt::settings_pack::listen_interfaces,"127.0.0.1:48977");
    p.set_bool(lt::settings_pack::enable_dht,false);
    p.set_bool(lt::settings_pack::enable_lsd,false);
#endif
    if(engine) engine->apply_settings(p);
    else engine=std::make_unique<lt::session>(p);
    if(deviceName=="pixelBlocked")engine->pause();
}
NSString *startTask(NSString *key,NSString *source,NSString *folder,NSString *resume,BOOL paused,int selection){
    return startPack(key,source,folder,resume,paused,selection<0 ? @[] : @[@(selection)],NO);
}
NSString *startPack(NSString *key,NSString *source,NSString *folder,NSString *resume,BOOL paused,NSArray<NSNumber *> *indices,BOOL temporary){
    try {
        lt::add_torrent_params p;
        NSData *data=[NSData dataWithContentsOfFile:resume];
        if(data) p=lt::read_resume_data({(char const*)data.bytes,(long)data.length});
        else if([source hasPrefix:@"magnet:"]) {
            p=lt::parse_magnet_uri(source.UTF8String);
            NSString *prefix=@"magnet:?xt=urn:btih:";
            if([source hasPrefix:prefix] && source.length==prefix.length+40 && p.info_hashes.has_v1()){
                NSString *hash=[source substringFromIndex:prefix.length];
                NSString *cache=[resume.stringByDeletingLastPathComponent stringByAppendingPathComponent:[hash stringByAppendingString:@".torrent"]];
                if([[NSFileManager defaultManager] fileExistsAtPath:cache]){
                    auto cached=lt::load_torrent_file(cache.fileSystemRepresentation);
                    if(cached.ti && cached.ti->info_hashes().v1==p.info_hashes.v1){
                        cached.trackers.clear();
                        cached.tracker_tiers.clear();
                        cached.http_seeds.clear();
                        cached.url_seeds.clear();
                        cached.flags|=lt::torrent_flags::override_trackers | lt::torrent_flags::override_web_seeds;
                        cached.url_seeds.push_back([str(cached.ti->name()) isEqualToString:@"Big Buck Bunny"] || [str(cached.ti->name()) isEqualToString:@"Sintel"] || [str(cached.ti->name()) isEqualToString:@"Cosmos Laundromat"] || [str(cached.ti->name()) isEqualToString:@"Tears of Steel"] ? "https://webtorrent.io/torrents/" : "https://archive.org/download/");
                        p=std::move(cached);
                    }
                }
            }
        }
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
        if(p.ti && !safeFiles(p.ti->files())) return @"Blocked risky file type or link in torrent";
        if(!p.renamed_files.empty())return @"Cannot safely restore renamed files";
        // Keep magnets metadata-only until the full file list passes review.
        bool pending=!p.ti;
        if(temporary || pending)p.flags |= lt::torrent_flags::upload_mode;
        else p.flags &= ~lt::torrent_flags::upload_mode;
        p.flags &= ~lt::torrent_flags::auto_managed;
        p.flags |= lt::torrent_flags::duplicate_is_error;
        if(paused) p.flags |= lt::torrent_flags::paused;
        else p.flags &= ~lt::torrent_flags::paused;
        auto h=engine->add_torrent(std::move(p));
        jobs[key.UTF8String]=h;
        if(pending)pendingReview.insert(key.UTF8String);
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
    if(pause || rejected.count(key.UTF8String))h.pause();else h.resume();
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
            if(pendingReview.erase(key.UTF8String)){
                if(!safeFiles(fs)){
                    rejected.insert(key.UTF8String);
                    h.pause();
                } else if(!streaming.count(key.UTF8String))h.unset_flags(lt::torrent_flags::upload_mode);
            }
            if(rejected.count(key.UTF8String))return @{@"error":@"Blocked risky file type or link in torrent"};
            auto priorities=h.get_file_priorities();
            for(auto i:fs.file_range())if(!fs.pad_file_at(i) && (size_t(int(i))>=priorities.size() || priorities[int(i)]!=lt::dont_download)){
                NSString *path=str(fs.file_path(i));
                [files addObject:path];
                if(size_t(int(i))<progress.size())verified[path]=@(progress[int(i)]);
                video[path]=@[@(int(i)),@(fs.file_size(i))];
            }
        }
        return @{@"hash":hash,@"verified":verified,@"name":str(s.name),@"files":files,@"video":video,@"done":@(s.total_wanted_done),
          @"finishedSeconds":@(s.finished_duration.count()),@"size":@(s.total_wanted),@"down":@(s.download_payload_rate),@"up":@(s.upload_payload_rate),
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
// Keep the playing file at normal priority and fetch one following file
// at low priority. Piece deadlines from videoChunk still win after seeks.
BOOL cacheVideo(NSString *key,int current,int next){
    try {
        auto id=key.UTF8String;
        if(!streaming.count(id) || pendingReview.count(id) || rejected.count(id))return NO;
        auto h=jobs.at(id);
        auto ti=h.torrent_file();
        if(!ti || current<0 || current>=ti->num_files() || next>=ti->num_files())return NO;
        auto const &fs=ti->files();
        std::vector<lt::download_priority_t> files(ti->num_files(),lt::dont_download);
        std::vector<lt::download_priority_t> pieces(ti->num_pieces(),lt::dont_download);
        for(int n:{next,current}){
            if(n<0)continue;
            auto i=lt::file_index_t{n};
            if(fs.pad_file_at(i) || fs.file_size(i)<=0)return NO;
            files[n]=n==current ? lt::default_priority : lt::low_priority;
            auto start=fs.file_offset(i);
            for(auto j=start/fs.piece_length();j<=(start+fs.file_size(i)-1)/fs.piece_length();++j)
                pieces[j]=files[n];
        }
        h.prioritize_files(files);
        h.prioritize_pieces(pieces);
        h.unset_flags(lt::torrent_flags::upload_mode);
        return YES;
    } catch(...) {return NO;}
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
    pendingReview.erase(key.UTF8String);rejected.erase(key.UTF8String);
    streaming.erase(key.UTF8String);
    auto it=jobs.find(key.UTF8String);
    if(it!=jobs.end()){engine->remove_torrent(it->second);jobs.erase(it);}
}
void shutdownEngine(){jobs.clear();streaming.clear();pendingReview.clear();rejected.clear();engine.reset();}

// Called on the same main queue as pollTask and forgetTask. An empty
// buffer means the requested range is still waiting for verified pieces.
static NSData *readChunk(NSString *key,int index,int64_t offset,int count,bool preview) {
    try {
        auto h=jobs.at(key.UTF8String);
        auto ti=h.torrent_file();
        if(pendingReview.count(key.UTF8String) || rejected.count(key.UTF8String))return nil;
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
        if(preview && !present(piece))return nil;
        // Temporary sessions fetch metadata first, then only player ranges
        // plus a small lookahead. Persistent transfers keep normal priorities.
        if(!preview && (status.flags & lt::torrent_flags::upload_mode) && streaming.count(key.UTF8String)){
            std::vector<lt::download_priority_t> priorities(ti->num_pieces(),lt::dont_download);
            int ahead=std::max(2,readAheadBytes/fs.piece_length());
            for(int n=piece;n<=std::min(last,piece+ahead);++n)priorities[n]=lt::default_priority;
            priorities[last]=lt::default_priority;
            h.prioritize_pieces(priorities);
            h.unset_flags(lt::torrent_flags::upload_mode);
        }
        if(!preview && streaming.count(key.UTF8String) && (!present(piece) ||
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
NSData *videoChunk(NSString *key,int index,int64_t offset,int count) {
    return readChunk(key,index,offset,count,false);
}
NSData *previewChunk(NSString *key,int index,int64_t offset,int count) {
    return readChunk(key,index,offset,count,true);
}
