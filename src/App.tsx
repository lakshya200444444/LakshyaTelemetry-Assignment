import React, { useState, useEffect, useCallback } from 'react';
import {
  SafeAreaView,
  StyleSheet,
  View,
  Text,
  TouchableOpacity,
  Alert,
  Dimensions,
  NativeEventEmitter,
  NativeModules,
  Modal,
} from 'react-native';
import { Picker } from '@react-native-picker/picker';
import CameraView from './components/CameraView';
import TelemetryDisplay from './components/TelemetryDisplay';
import CameraTelemetryService from './services/CameraTelemetryService';
import { CameraTelemetryEvents } from './types/CameraTelemetryModule';

const { width, height } = Dimensions.get('window');

const App: React.FC = () => {
  const [isRecording, setIsRecording] = useState(false);
  const [isCameraReady, setIsCameraReady] = useState(false);
  const [showTelemetry, setShowTelemetry] = useState(true);
  const [showSettings, setShowSettings] = useState(false);
  const [preRecordDuration, setPreRecordDuration] = useState(5);
  const [postRecordDuration, setPostRecordDuration] = useState(5);
  const [recordingStartTime, setRecordingStartTime] = useState<number | null>(null);
  const [latency, setLatency] = useState<number | null>(null);

  useEffect(() => {
    setupEventListeners();
    initializeCamera();
    
    return () => {
      cleanupEventListeners();
    };
  }, []);

  const initializeCamera = async () => {
    try {
      if (!CameraTelemetryService.isAvailable()) {
        Alert.alert(
          'Camera Unavailable',
          'Camera telemetry native module is not available in this build. Please rebuild the iOS app (open the .xcworkspace) and ensure New Architecture is disabled.'
        );
        return;
      }
      await CameraTelemetryService.setupCamera();
      await CameraTelemetryService.startPreview();
      setIsCameraReady(true);
    } catch (error) {
      console.error('Failed to initialize camera:', error);

      const message =
        error instanceof Error
          ? error.message
          : typeof error === 'string'
            ? error
            : JSON.stringify(error);

      Alert.alert(
        'Error',
        `Failed to initialize camera: ${message}\n\nIf you are running on Simulator, camera capture/recording may not be available. Try a real iPhone for full camera + audio recording.`
      );
    }
  };

  const setupEventListeners = () => {
    const { CameraTelemetryModule } = NativeModules;
    if (!CameraTelemetryModule) return;

    const eventEmitter = new NativeEventEmitter(CameraTelemetryModule);

    eventEmitter.addListener(CameraTelemetryEvents.RECORDING_STARTED, (data) => {
      console.log('Recording started:', data);
      setRecordingStartTime(data.timestamp);
    });

    eventEmitter.addListener(CameraTelemetryEvents.RECORDING_STOPPED, (data) => {
      console.log('Recording stopped:', data);
      setIsRecording(false);
      setLatency(data.latency);
      Alert.alert(
        'Recording Complete',
        `Video saved to Photos!\nLatency: ${data.latency.toFixed(2)}ms`
      );
    });

    eventEmitter.addListener(CameraTelemetryEvents.ERROR, (data) => {
      console.error('Camera error:', data);
      Alert.alert('Camera Error', data.error || 'An unknown error occurred');
      setIsRecording(false);
    });
  };

  const cleanupEventListeners = () => {
    // Cleanup would go here if we stored the subscriptions
  };

  const handleRecordButtonPress = async () => {
    if (isRecording) {
      try {
        await CameraTelemetryService.stopRecording();
        setIsRecording(false);
      } catch (error) {
        console.error('Failed to stop recording:', error);
        Alert.alert('Error', 'Failed to stop recording');
      }
    } else {
      try {
        await CameraTelemetryService.setBufferDurations({
          preRecordDuration,
          postRecordDuration,
        });
        await CameraTelemetryService.startRecording({
          preRecordDuration,
          postRecordDuration,
        });
        setIsRecording(true);
        setLatency(null);
      } catch (error) {
        console.error('Failed to start recording:', error);
        Alert.alert('Error', 'Failed to start recording');
      }
    }
  };

  const handleSettingsPress = () => {
    setShowSettings(true);
  };

  const applySettings = () => {
    setShowSettings(false);
  };

  return (
    <SafeAreaView style={styles.container}>
      <View style={styles.cameraContainer}>
        {isCameraReady && <CameraView style={styles.camera} />}
        
        <TelemetryDisplay isVisible={showTelemetry} />
        
        <View style={styles.topControls}>
          <TouchableOpacity
            style={styles.settingsButton}
            onPress={handleSettingsPress}
          >
            <Text style={styles.settingsButtonText}>⚙️</Text>
          </TouchableOpacity>
          
          <TouchableOpacity
            style={styles.telemetryButton}
            onPress={() => setShowTelemetry(!showTelemetry)}
          >
            <Text style={styles.telemetryButtonText}>
              {showTelemetry ? '📊' : '📈'}
            </Text>
          </TouchableOpacity>
        </View>
        
        <View style={styles.bottomControls}>
          <TouchableOpacity
            style={[
              styles.recordButton,
              isRecording ? styles.recordButtonActive : styles.recordButtonInactive,
            ]}
            onPress={handleRecordButtonPress}
            disabled={!isCameraReady}
          >
            <View style={[
              styles.recordButtonInner,
              isRecording ? styles.recordButtonInnerActive : styles.recordButtonInnerInactive,
            ]}>
              <Text style={styles.recordButtonText}>
                {isRecording ? '⏹️' : '⏺️'}
              </Text>
            </View>
          </TouchableOpacity>
          
          <Text style={styles.statusText}>
            {isRecording ? 'Recording...' : 'Ready'}
          </Text>
          
          {latency !== null && (
            <Text style={styles.latencyText}>
              Latency: {latency.toFixed(2)}ms
            </Text>
          )}
        </View>
      </View>

      <Modal
        visible={showSettings}
        animationType="slide"
        transparent={true}
        onRequestClose={() => setShowSettings(false)}
      >
        <View style={styles.modalOverlay}>
          <View style={styles.modalContent}>
            <Text style={styles.modalTitle}>Recording Settings</Text>
            
            <View style={styles.settingRow}>
              <Text style={styles.settingLabel}>Pre-record Duration:</Text>
              <Picker
                selectedValue={preRecordDuration}
                style={styles.picker}
                onValueChange={(itemValue: number) => setPreRecordDuration(itemValue)}
              >
                <Picker.Item label="3 seconds" value={3} />
                <Picker.Item label="5 seconds" value={5} />
                <Picker.Item label="10 seconds" value={10} />
              </Picker>
            </View>
            
            <View style={styles.settingRow}>
              <Text style={styles.settingLabel}>Post-record Duration:</Text>
              <Picker
                selectedValue={postRecordDuration}
                style={styles.picker}
                onValueChange={(itemValue: number) => setPostRecordDuration(itemValue)}
              >
                <Picker.Item label="3 seconds" value={3} />
                <Picker.Item label="5 seconds" value={5} />
                <Picker.Item label="10 seconds" value={10} />
              </Picker>
            </View>
            
            <View style={styles.modalButtons}>
              <TouchableOpacity
                style={styles.cancelButton}
                onPress={() => setShowSettings(false)}
              >
                <Text style={styles.cancelButtonText}>Cancel</Text>
              </TouchableOpacity>
              
              <TouchableOpacity
                style={styles.applyButton}
                onPress={applySettings}
              >
                <Text style={styles.applyButtonText}>Apply</Text>
              </TouchableOpacity>
            </View>
          </View>
        </View>
      </Modal>
    </SafeAreaView>
  );
};

const styles = StyleSheet.create({
  container: {
    flex: 1,
    backgroundColor: 'black',
  },
  cameraContainer: {
    flex: 1,
    position: 'relative',
  },
  camera: {
    flex: 1,
  },
  topControls: {
    position: 'absolute',
    top: 50,
    left: 10,
    flexDirection: 'row',
    zIndex: 1000,
  },
  settingsButton: {
    backgroundColor: 'rgba(0, 0, 0, 0.7)',
    padding: 10,
    borderRadius: 25,
    marginRight: 10,
  },
  settingsButtonText: {
    fontSize: 20,
  },
  telemetryButton: {
    backgroundColor: 'rgba(0, 0, 0, 0.7)',
    padding: 10,
    borderRadius: 25,
  },
  telemetryButtonText: {
    fontSize: 20,
  },
  bottomControls: {
    position: 'absolute',
    bottom: 50,
    left: 0,
    right: 0,
    alignItems: 'center',
    zIndex: 1000,
  },
  recordButton: {
    width: 80,
    height: 80,
    borderRadius: 40,
    justifyContent: 'center',
    alignItems: 'center',
    marginBottom: 15,
  },
  recordButtonInactive: {
    backgroundColor: 'rgba(255, 255, 255, 0.3)',
  },
  recordButtonActive: {
    backgroundColor: 'rgba(255, 0, 0, 0.8)',
  },
  recordButtonInner: {
    width: 60,
    height: 60,
    borderRadius: 30,
    justifyContent: 'center',
    alignItems: 'center',
  },
  recordButtonInnerInactive: {
    backgroundColor: 'rgba(255, 255, 255, 0.8)',
  },
  recordButtonInnerActive: {
    backgroundColor: 'rgba(255, 255, 255, 0.9)',
  },
  recordButtonText: {
    fontSize: 24,
  },
  statusText: {
    color: 'white',
    fontSize: 16,
    fontWeight: 'bold',
    marginBottom: 5,
  },
  latencyText: {
    color: '#4CAF50',
    fontSize: 14,
  },
  modalOverlay: {
    flex: 1,
    backgroundColor: 'rgba(0, 0, 0, 0.5)',
    justifyContent: 'center',
    alignItems: 'center',
  },
  modalContent: {
    backgroundColor: 'white',
    padding: 20,
    borderRadius: 10,
    width: width * 0.8,
    maxWidth: 300,
  },
  modalTitle: {
    fontSize: 18,
    fontWeight: 'bold',
    marginBottom: 20,
    textAlign: 'center',
  },
  settingRow: {
    marginBottom: 20,
  },
  settingLabel: {
    fontSize: 16,
    marginBottom: 5,
    color: '#333',
  },
  picker: {
    height: 50,
    width: '100%',
  },
  modalButtons: {
    flexDirection: 'row',
    justifyContent: 'space-between',
    marginTop: 20,
  },
  cancelButton: {
    flex: 1,
    backgroundColor: '#ccc',
    padding: 12,
    borderRadius: 5,
    marginRight: 10,
  },
  cancelButtonText: {
    textAlign: 'center',
    color: '#333',
    fontWeight: 'bold',
  },
  applyButton: {
    flex: 1,
    backgroundColor: '#007AFF',
    padding: 12,
    borderRadius: 5,
    marginLeft: 10,
  },
  applyButtonText: {
    textAlign: 'center',
    color: 'white',
    fontWeight: 'bold',
  },
});

export default App;
