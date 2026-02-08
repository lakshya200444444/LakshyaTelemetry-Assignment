import { NativeModule, NativeEventEmitter, EmitterSubscription } from 'react-native';

export interface TelemetryData {
  cpuUsage: number;
  memoryUsage: number;
  gpuUsage: number;
  timestamp: number;
}

export interface RecordingOptions {
  preRecordDuration?: number;
  postRecordDuration?: number;
}

export interface BufferDurations {
  preRecordDuration: number;
  postRecordDuration: number;
}

export interface PreviewViewInfo {
  width: number;
  height: number;
}

export default interface CameraTelemetryModule extends NativeModule {
  setupCamera(): Promise<string>;
  startPreview(): Promise<string>;
  startRecording(options?: RecordingOptions): Promise<string>;
  stopRecording(): Promise<string>;
  setBufferDurations(durations: BufferDurations): Promise<string>;
  getPreviewView(): Promise<PreviewViewInfo>;
}

export const CameraTelemetryEvents = {
  RECORDING_STARTED: 'onRecordingStarted',
  RECORDING_STOPPED: 'onRecordingStopped',
  ERROR: 'onError',
  TELEMETRY_UPDATE: 'onTelemetryUpdate',
} as const;
