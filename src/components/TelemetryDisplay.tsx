import React, { useEffect, useState } from 'react';
import { View, Text, StyleSheet, Dimensions } from 'react-native';
import { NativeEventEmitter, NativeModules } from 'react-native';
import type { TelemetryData } from '../types/CameraTelemetryModule';
import { CameraTelemetryEvents } from '../types/CameraTelemetryModule';

interface TelemetryDisplayProps {
  isVisible: boolean;
}

const TelemetryDisplay: React.FC<TelemetryDisplayProps> = ({ isVisible }) => {
  const [telemetry, setTelemetry] = useState<TelemetryData>({
    cpuUsage: 0,
    memoryUsage: 0,
    gpuUsage: 0,
    timestamp: 0,
  });

  useEffect(() => {
    if (!isVisible) return;

    const { CameraTelemetryModule } = NativeModules;
    if (!CameraTelemetryModule) return;

    const eventEmitter = new NativeEventEmitter(CameraTelemetryModule);

    const subscription = eventEmitter.addListener(
      CameraTelemetryEvents.TELEMETRY_UPDATE,
      (data: TelemetryData) => {
        setTelemetry(data);
      }
    );

    return () => {
      subscription.remove();
    };
  }, [isVisible]);

  if (!isVisible) return null;

  return (
    <View style={styles.container}>
      <View style={styles.telemetryPanel}>
        <Text style={styles.title}>System Telemetry</Text>
        
        <View style={styles.metricRow}>
          <Text style={styles.metricLabel}>CPU:</Text>
          <Text style={styles.metricValue}>{telemetry.cpuUsage.toFixed(1)}%</Text>
        </View>
        
        <View style={styles.metricRow}>
          <Text style={styles.metricLabel}>Memory:</Text>
          <Text style={styles.metricValue}>{telemetry.memoryUsage.toFixed(1)} MB</Text>
        </View>
        
        <View style={styles.metricRow}>
          <Text style={styles.metricLabel}>GPU:</Text>
          <Text style={styles.metricValue}>{telemetry.gpuUsage.toFixed(1)}%</Text>
        </View>
        
        <Text style={styles.timestamp}>
          Last: {new Date(telemetry.timestamp * 1000).toLocaleTimeString()}
        </Text>
      </View>
    </View>
  );
};

const styles = StyleSheet.create({
  container: {
    position: 'absolute',
    top: 50,
    right: 10,
    zIndex: 1000,
  },
  telemetryPanel: {
    backgroundColor: 'rgba(0, 0, 0, 0.7)',
    padding: 12,
    borderRadius: 8,
    minWidth: 150,
  },
  title: {
    color: '#fff',
    fontSize: 12,
    fontWeight: 'bold',
    marginBottom: 8,
    textAlign: 'center',
  },
  metricRow: {
    flexDirection: 'row',
    justifyContent: 'space-between',
    alignItems: 'center',
    marginBottom: 4,
  },
  metricLabel: {
    color: '#ccc',
    fontSize: 11,
  },
  metricValue: {
    color: '#4CAF50',
    fontSize: 11,
    fontWeight: 'bold',
  },
  timestamp: {
    color: '#888',
    fontSize: 9,
    marginTop: 6,
    textAlign: 'center',
  },
});

export default TelemetryDisplay;
