import { NativeModules, Platform } from 'react-native';
import type { CameraTelemetryModule } from '../types/CameraTelemetryModule';

const { CameraTelemetryModule: NativeCameraTelemetry } = NativeModules;

export default class CameraTelemetryService {
  static isAvailable(): boolean {
    return Platform.OS === 'ios' && !!NativeCameraTelemetry;
  }

  static async setupCamera(): Promise<string> {
    if (!this.isAvailable()) {
      throw new Error('Camera telemetry module is not available');
    }
    return NativeCameraTelemetry.setupCamera();
  }

  static async startPreview(): Promise<string> {
    if (!this.isAvailable()) {
      throw new Error('Camera telemetry module is not available');
    }
    return NativeCameraTelemetry.startPreview();
  }

  static async startRecording(options?: { preRecordDuration?: number; postRecordDuration?: number }): Promise<string> {
    if (!this.isAvailable()) {
      throw new Error('Camera telemetry module is not available');
    }
    return NativeCameraTelemetry.startRecording(options || {});
  }

  static async stopRecording(): Promise<string> {
    if (!this.isAvailable()) {
      throw new Error('Camera telemetry module is not available');
    }
    return NativeCameraTelemetry.stopRecording();
  }

  static async setBufferDurations(durations: { preRecordDuration: number; postRecordDuration: number }): Promise<string> {
    if (!this.isAvailable()) {
      throw new Error('Camera telemetry module is not available');
    }
    return NativeCameraTelemetry.setBufferDurations(durations);
  }

  static async getPreviewView(): Promise<{ width: number; height: number }> {
    if (!this.isAvailable()) {
      throw new Error('Camera telemetry module is not available');
    }
    return NativeCameraTelemetry.getPreviewView();
  }
}
