import React, { useEffect, useMemo, useRef, useState } from 'react';
import {
  Alert,
  Linking,
  Platform,
  StyleSheet,
  Text,
  TextInput,
  TouchableOpacity,
  View,
} from 'react-native';
import AsyncStorage from '@react-native-async-storage/async-storage';
import RNFS from 'react-native-fs';
import AudioRecorderPlayer, {
  AudioEncoderAndroidType,
  AudioSet,
  OutputFormatAndroidType,
} from 'react-native-audio-recorder-player';
import { PERMISSIONS, RESULTS, check, request } from 'react-native-permissions';

type RecordingMode = 'audio_note' | 'AI_task';

const DEFAULT_AUDIO_NOTE_FOLDER =
  `${RNFS.ExternalStorageDirectoryPath}/obsidian/09_audio_video_notes/audio_notes`;
const DEFAULT_AI_TASK_FOLDER =
  `${RNFS.ExternalStorageDirectoryPath}/obsidian/09_audio_video_notes/AI_task`;

const STORAGE_KEY_AUDIO_NOTE = 'folder_audio_note';
const STORAGE_KEY_AI_TASK    = 'folder_ai_task';

function formatNowForFileName(date: Date): string {
  const yyyy = date.getFullYear().toString();
  const mm = String(date.getMonth() + 1).padStart(2, '0');
  const dd = String(date.getDate()).padStart(2, '0');
  const hh = String(date.getHours()).padStart(2, '0');
  const mi = String(date.getMinutes()).padStart(2, '0');
  const ss = String(date.getSeconds()).padStart(2, '0');
  return `${yyyy}${mm}${dd}${hh}${mi}${ss}`;
}

async function hasStorageWriteAccess(): Promise<boolean> {
  if (Platform.OS !== 'android') return true;

  if (Platform.Version >= 30) {
    try {
      const testPath = `${RNFS.ExternalStorageDirectoryPath}/.audio_note_perm_test`;
      await RNFS.writeFile(testPath, '', 'utf8');
      await RNFS.unlink(testPath);
      return true;
    } catch {
      return false;
    }
  }

  const state = await check(PERMISSIONS.ANDROID.WRITE_EXTERNAL_STORAGE);
  if (state === RESULTS.GRANTED) return true;

  const requested = await request(PERMISSIONS.ANDROID.WRITE_EXTERNAL_STORAGE);
  return requested === RESULTS.GRANTED;
}

async function hasMicAccess(): Promise<boolean> {
  if (Platform.OS !== 'android') return true;

  const current = await check(PERMISSIONS.ANDROID.RECORD_AUDIO);
  if (current === RESULTS.GRANTED) return true;

  const requested = await request(PERMISSIONS.ANDROID.RECORD_AUDIO);
  return requested === RESULTS.GRANTED;
}

export default function AudioNoteRecorderScreen() {
  const recorder = useMemo(() => new AudioRecorderPlayer(), []);
  const [selectedMode, setSelectedMode] = useState<RecordingMode>('audio_note');
  const [isRecording, setIsRecording] = useState(false);
  const [statusText, setStatusText] = useState('Hold to record');
  const [savedOk, setSavedOk] = useState(false);
  const [lastSavedName, setLastSavedName] = useState<string | null>(null);
  const currentPathRef = useRef<string | null>(null);

  const [showSettings, setShowSettings] = useState(false);
  const [audioNoteFolder, setAudioNoteFolder] = useState(DEFAULT_AUDIO_NOTE_FOLDER);
  const [aiTaskFolder, setAiTaskFolder]       = useState(DEFAULT_AI_TASK_FOLDER);
  const [draftAudioNote, setDraftAudioNote]   = useState(DEFAULT_AUDIO_NOTE_FOLDER);
  const [draftAiTask, setDraftAiTask]         = useState(DEFAULT_AI_TASK_FOLDER);

  useEffect(() => {
    (async () => {
      const an = await AsyncStorage.getItem(STORAGE_KEY_AUDIO_NOTE);
      const ai = await AsyncStorage.getItem(STORAGE_KEY_AI_TASK);
      if (an) { setAudioNoteFolder(an); setDraftAudioNote(an); }
      if (ai) { setAiTaskFolder(ai);   setDraftAiTask(ai); }
    })();
  }, []);

  function getOutputFolder(mode: RecordingMode): string {
    return mode === 'audio_note' ? audioNoteFolder : aiTaskFolder;
  }

  async function saveFolderSettings() {
    await AsyncStorage.setItem(STORAGE_KEY_AUDIO_NOTE, draftAudioNote);
    await AsyncStorage.setItem(STORAGE_KEY_AI_TASK, draftAiTask);
    setAudioNoteFolder(draftAudioNote);
    setAiTaskFolder(draftAiTask);
    setShowSettings(false);
  }

  async function startRecording() {
    if (isRecording) return;

    const micGranted = await hasMicAccess();
    if (!micGranted) {
      Alert.alert('Microphone required', 'Please grant microphone permission for recording.');
      return;
    }

    const storageGranted = await hasStorageWriteAccess();
    if (!storageGranted) {
      if (Platform.Version >= 30) {
        Alert.alert(
          'Storage permission needed',
          'Android 11+ requires All files access to write into your Obsidian folder.',
          [
            { text: 'Cancel', style: 'cancel' },
            { text: 'Open Settings', onPress: () => Linking.sendIntent('android.settings.MANAGE_ALL_FILES_ACCESS_PERMISSION') },
          ],
        );
      } else {
        Alert.alert('Storage required', 'Please grant storage permission.');
      }
      return;
    }

    try {
      const outputDir = getOutputFolder(selectedMode);
      await RNFS.mkdir(outputDir);

      const timestamp = formatNowForFileName(new Date());
      const outputPath = `${outputDir}/audio_note_${timestamp}.m4a`;
      currentPathRef.current = outputPath;

      const audioSet: AudioSet = {
        AudioEncoderAndroid: AudioEncoderAndroidType.AAC,
        OutputFormatAndroid: OutputFormatAndroidType.MPEG_4,
      };

      await recorder.startRecorder(outputPath, audioSet);
      setIsRecording(true);
      setSavedOk(false);
      setStatusText('Recording... release to save');
    } catch (e: any) {
      currentPathRef.current = null;
      setStatusText('Ready');
      Alert.alert('Start failed', e?.message ?? 'Could not start recording.');
    }
  }

  async function stopRecording() {
    if (!isRecording) return;

    try {
      const path = await recorder.stopRecorder();
      setIsRecording(false);

      const expected = currentPathRef.current;
      const finalPath = expected ?? path;
      currentPathRef.current = null;

      if (!finalPath) {
        setStatusText('Saved');
        setSavedOk(true);
        return;
      }

      const exists = await RNFS.exists(finalPath);
      if (!exists) {
        setStatusText('Save failed');
        Alert.alert('Save failed', 'Recording ended, but no output file was found.');
        return;
      }

      setLastSavedName(finalPath.split('/').pop() ?? finalPath);
      setStatusText('Saved');
      setSavedOk(true);
    } catch (e: any) {
      setIsRecording(false);
      currentPathRef.current = null;
      setStatusText('Ready');
      Alert.alert('Stop failed', e?.message ?? 'Could not stop recording.');
    }
  }

  return (
    <View style={s.container}>

      {/* Mode buttons — full width */}
      <View style={s.modeRow}>
        <TouchableOpacity
          style={[s.modeButton, selectedMode === 'audio_note' ? s.modeButtonActive : undefined]}
          onPress={() => setSelectedMode('audio_note')}
          disabled={isRecording}
        >
          <Text style={[s.modeText, selectedMode === 'audio_note' ? s.modeTextActive : undefined]}>
            audio_note
          </Text>
        </TouchableOpacity>
        <TouchableOpacity
          style={[s.modeButton, selectedMode === 'AI_task' ? s.modeButtonActive : undefined]}
          onPress={() => setSelectedMode('AI_task')}
          disabled={isRecording}
        >
          <Text style={[s.modeText, selectedMode === 'AI_task' ? s.modeTextActive : undefined]}>
            AI_task
          </Text>
        </TouchableOpacity>
      </View>

      {/* Record button */}
      <TouchableOpacity
        style={[s.recordButton, isRecording ? s.recording : undefined]}
        onPressIn={startRecording}
        onPressOut={stopRecording}
        activeOpacity={0.8}
      >
        <Text style={s.recordText}>{isRecording ? 'RELEASE' : 'HOLD'}</Text>
      </TouchableOpacity>

      {/* Status */}
      <Text style={[s.status, savedOk ? s.statusSaved : undefined]}>{statusText}</Text>

      {/* Last saved filename */}
      {!!lastSavedName && (
        <Text style={s.lastSaved}>Last saved: {lastSavedName}</Text>
      )}

      {/* Settings toggle */}
      <TouchableOpacity
        style={s.settingsToggle}
        onPress={() => {
          setDraftAudioNote(audioNoteFolder);
          setDraftAiTask(aiTaskFolder);
          setShowSettings(v => !v);
        }}
      >
        <Text style={s.settingsToggleText}>{showSettings ? 'Hide settings ▲' : 'Settings ▼'}</Text>
      </TouchableOpacity>

      {showSettings && (
        <View style={s.settingsPanel}>
          <Text style={s.settingsLabel}>audio_note folder</Text>
          <TextInput
            style={s.settingsInput}
            value={draftAudioNote}
            onChangeText={setDraftAudioNote}
            autoCapitalize="none"
            autoCorrect={false}
            placeholderTextColor="#6b7280"
          />
          <Text style={s.settingsLabel}>AI_task folder</Text>
          <TextInput
            style={s.settingsInput}
            value={draftAiTask}
            onChangeText={setDraftAiTask}
            autoCapitalize="none"
            autoCorrect={false}
            placeholderTextColor="#6b7280"
          />
          <TouchableOpacity style={s.saveButton} onPress={saveFolderSettings}>
            <Text style={s.saveButtonText}>Save</Text>
          </TouchableOpacity>
        </View>
      )}
    </View>
  );
}

const s = StyleSheet.create({
  container: {
    flex: 1,
    backgroundColor: '#111827',
    paddingHorizontal: 12,
    paddingTop: 60,
  },
  modeRow: {
    flexDirection: 'row',
    marginBottom: 32,
    gap: 8,
  },
  modeButton: {
    flex: 1,
    paddingVertical: 12,
    borderRadius: 10,
    backgroundColor: '#1f2937',
    alignItems: 'center',
  },
  modeButtonActive: {
    backgroundColor: '#3b82f6',
  },
  modeText: {
    color: '#9ca3af',
    fontWeight: '600',
    fontSize: 16,
  },
  modeTextActive: {
    color: '#eaf2ff',
  },
  recordButton: {
    width: 220,
    height: 220,
    borderRadius: 110,
    alignSelf: 'center',
    backgroundColor: '#ef4444',
    alignItems: 'center',
    justifyContent: 'center',
    shadowColor: '#ef4444',
    shadowOpacity: 0.35,
    shadowRadius: 16,
    shadowOffset: { width: 0, height: 8 },
    elevation: 8,
  },
  recording: {
    backgroundColor: '#b91c1c',
    transform: [{ scale: 0.96 }],
  },
  recordText: {
    color: '#ffffff',
    fontSize: 30,
    fontWeight: '800',
    letterSpacing: 1.5,
  },
  status: {
    color: '#d1d5db',
    textAlign: 'center',
    marginTop: 28,
    fontSize: 15,
  },
  statusSaved: {
    color: '#22c55e',
    fontWeight: '700',
  },
  lastSaved: {
    color: '#9ca3af',
    textAlign: 'center',
    fontSize: 12,
    marginTop: 8,
    fontFamily: 'monospace',
  },
  settingsToggle: {
    marginTop: 32,
    alignSelf: 'center',
    padding: 8,
  },
  settingsToggleText: {
    color: '#6b7280',
    fontSize: 13,
  },
  settingsPanel: {
    marginTop: 8,
    backgroundColor: '#1f2937',
    borderRadius: 10,
    padding: 16,
  },
  settingsLabel: {
    color: '#9ca3af',
    fontSize: 12,
    marginBottom: 4,
    marginTop: 8,
  },
  settingsInput: {
    backgroundColor: '#111827',
    color: '#e5e7eb',
    fontSize: 12,
    fontFamily: 'monospace',
    borderRadius: 6,
    paddingHorizontal: 10,
    paddingVertical: 8,
    borderWidth: 1,
    borderColor: '#374151',
  },
  saveButton: {
    marginTop: 14,
    backgroundColor: '#3b82f6',
    borderRadius: 8,
    paddingVertical: 10,
    alignItems: 'center',
  },
  saveButtonText: {
    color: '#fff',
    fontWeight: '700',
    fontSize: 14,
  },
});
