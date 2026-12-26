import { spawnSync } from 'node:child_process';
import { mkdirSync, mkdtempSync, readdirSync, copyFileSync, cpSync, existsSync, utimesSync } from 'node:fs';
import { resolve, join, relative } from 'node:path';

const command=process.argv[2]||'build';
const root=resolve(import.meta.dirname,'..');
const intel=process.argv.includes('--intel');
const levelA=process.argv.includes('--level-a');
const powerUp=process.argv.includes('--power-up');
if(powerUp && (command!=='build' || levelA)) throw new Error('Use mac:build -- --intel --power-up without --level-a.');
if(intel && !['build','test','phone-test','course-layout'].includes(command)) throw new Error('--intel is for native builds and offline checks only.');
if(levelA && command!=='build') throw new Error('Use mac:build -- --level-a for a separate app. The installer does not import books.');
function run(cmd,args){const r=spawnSync(cmd,args,{cwd:root,stdio:'inherit'});if(r.status!==0)process.exit(r.status||1);}
if(!['build','install','test','course-layout','live','tts-test','phone-test','phone-live','greeting-live','story-live','experience-live','content-eval'].includes(command))throw new Error('Unknown macOS command.');
run('python3',[join(root,'scripts/check-specs.py')]);
const native=join(root,intel?'build/native-intel':'build/native');
mkdirSync(native,{recursive:true});
const core=['ContentLibrary.swift','ClassicalKnowledge.swift','ContentQuality.swift','Models.swift','ConversationLabels.swift','LocalStore.swift','Credentials.swift','ResponseStream.swift','VoiceStyle.swift','VoiceIntent.swift','SpeechRecognition.swift','OpenAIClient.swift','CompanionEngine.swift','StoryArtwork.swift','PartnerTools.swift','LocalTTS.swift','TeacherSpeech.swift','PetSprites.swift','PetBehavior.swift','RealtimeWire.swift','VoiceTurns.swift','VoiceTurnPolicy.swift','RealtimeNarrator.swift','CallAudio.swift','RealtimeCall.swift','NativeVoice.swift','PictureBook.swift','PictureBookLesson.swift','PictureBookSpelling.swift','PictureBookPath.swift','PictureBookLevelB.swift','PictureBookLevelC.swift','PictureBookLevelD.swift','PictureBookPractice.swift','PowerUpCourse.swift','PowerUpMissionPages.swift','PowerUpGuidance.swift','AppModel.swift','PlayfulUI.swift'].map(f=>join(root,'macos/Sources',f));
const flags=['-swift-version','5','-target',intel?'x86_64-apple-macosx14.0':'arm64-apple-macosx14.0','-framework','AppKit','-framework','SwiftUI','-framework','AVFoundation','-framework','AVKit','-framework','Speech','-framework','Security','-lsqlite3'];
if(command==='course-layout'){
  const target=join(native,'PowerUpCourseLayoutTests');
  const sources=readdirSync(join(root,'macos/Sources')).filter(f=>f.endsWith('.swift') && f!=='TinyTalesApp.swift').map(f=>join(root,'macos/Sources',f));
  run('xcrun',['swiftc',...flags,...sources,join(root,'macos/Tests/PowerUpCourseLayoutTests.swift'),'-o',target]);
  run(target,process.argv.slice(3).filter(arg=>arg!=='--intel'));
}else if(['test','live','tts-test','phone-test','phone-live','greeting-live','story-live','experience-live','content-eval'].includes(command)){
  const phone=command.startsWith('phone-');
  const evaluation=command==='content-eval';
  const target=join(native,evaluation?'ContentEvals':phone?'PhoneTests':'NativeTests');
  if(phone || command==='test'){
    const scenes=join(root,'macos/Resources/Scenes');
    cpSync(scenes,join(native,'Scenes'),{recursive:true,filter:path=>path===scenes||path.endsWith('-vision.png')});
  }
  const extraTests=phone?['VoiceTurnTests.swift','TeacherSpeechTests.swift','NaturalTurnTests.swift','NaturalTurnLive.swift','DuplexLive.swift','VoiceLiveTests.swift','VoiceReliabilityTests.swift','VoiceReliabilityLive.swift','ArtworkPhoneLive.swift','SoftVoiceLive.swift','ClassicalKnowledgePhoneTests.swift','ConversationLabelsPhoneTests.swift','BackgroundConversationFixtures.swift','BackgroundConversationPhoneTests.swift','ConversationToolPhoneTests.swift','ConversationHistoryPhoneTests.swift','CallBoundaryTests.swift','PictureBookPhoneTests.swift','PowerUpCoursePhoneTests.swift']:evaluation?[]:['TeacherVoiceEvals.swift','PetBehaviorTests.swift','ArtworkTests.swift','ArtworkLive.swift','ConversationDeletionTests.swift','ConversationHistoryTests.swift','ConversationLabelsTests.swift','BackgroundConversationFixtures.swift','BackgroundConversationTests.swift','ClassicalKnowledgeTests.swift','ConversationToolTests.swift','PlayfulUITests.swift','PictureBookTests.swift','PowerUpCourseTests.swift','PowerUpCourseKeys.swift'];
  run('xcrun',['swiftc',...flags,...core,join(root,`macos/Tests/${evaluation?'ContentEvals':phone?'PhoneTests':'NativeTests'}.swift`),...extraTests.map(f=>join(root,'macos/Tests',f)),'-o',target]);
  run(target,evaluation?process.argv.slice(3):command==='live'||command==='phone-live'?['--live']:command==='tts-test'?['--tts-local']:command==='greeting-live'?['--greeting-live']:command==='story-live'?['--story-live']:command==='experience-live'?['--experience-live']:[]);
}else{
  // A private build must never leave books or an Intel binary in the regular install tree.
  const privateBuild=intel||levelA||powerUp;
  const output=privateBuild?mkdtempSync(join(root,'build/private-mac-')):join(root,'build/macos');
  const app=join(output,'小小故事屋.app');
  run(process.execPath,['--import','tsx','scripts/native-assets.ts']);
  mkdirSync(join(app,'Contents/MacOS'),{recursive:true});mkdirSync(join(app,'Contents/Resources'),{recursive:true});
  const sources=readdirSync(join(root,'macos/Sources')).filter(f=>f.endsWith('.swift')).map(f=>join(root,'macos/Sources',f));
  run('xcrun',['swiftc','-O',...flags,...sources,'-o',join(app,'Contents/MacOS/TinyTales')]);
  copyFileSync(join(root,'macos/Info.plist'),join(app,'Contents/Info.plist'));
  const resources=join(root,'macos/Resources');
  const excluded=new Set(['Brand/imagegen.json','Companions/hoots.webp','Companions/provenance.json']);
  cpSync(resources,join(app,'Contents/Resources'),{recursive:true,
    filter:path=>{
      const rel=relative(resources,path);
      return rel!=='Books' && rel!=='Courses' && (!privateBuild || !excluded.has(rel));
    }});
  if(levelA) run('python3',[join(root,'scripts/bundle-level-a.py'),join(app,'Contents/Resources/Books/raz-a')]);
  if(powerUp){
    const guides=join(root,'build/powerup-guides');
    run('python3',[join(root,'scripts/render-powerup-guides.py'),guides]);
    run('python3',[join(root,'scripts/bundle-powerup.py'),join(app,'Contents/Resources/Courses/powerup-0'),guides]);
  }
  run('iconutil',['-c','icns',join(root,'build/TinyTales.iconset'),'-o',join(app,'Contents/Resources/TinyTales.icns')]);
  run('python3',[join(root,'scripts/sign-macos.py'),app]);
  run('codesign',['--verify','--deep','--strict',app]);
  console.log(`Built: ${app}`);
  if(command==='install'){
    run('python3',[join(root,'scripts/install-qwen-tts.py')]);
    run('python3',[join(root,'scripts/install-runtime-resources.py')]);
    const installed='/Applications/小小故事屋.app';
    if(existsSync(installed)){
      const backupDirectory=join(root,'build/install-backups.noindex');mkdirSync(backupDirectory,{recursive:true});
      const backup=join(backupDirectory,`小小故事屋-${new Date().toISOString().replace(/[:.]/g,'-')}.app`);
      run('ditto',[installed,backup]);console.log(`Previous app preserved: ${backup}`);
    }
    // Keep the installed bundle's directory identity so existing shortcuts do not
    // follow a renamed old app into a backup directory.
    run('ditto',[app,installed]);
    const now=new Date();utimesSync(installed,now,now);
    run('codesign',['--verify','--deep','--strict',installed]);
    run('/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister',['-f',installed]);
    console.log(`Installed and registered: ${installed}`);
  }
}
