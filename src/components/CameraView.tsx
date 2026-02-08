import React from 'react';
import { requireNativeComponent, ViewStyle, StyleSheet } from 'react-native';

interface CameraViewProps {
  style?: ViewStyle;
  onLayout?: (event: any) => void;
}

const CameraViewNative = requireNativeComponent<CameraViewProps>('CameraView');

const CameraView: React.FC<CameraViewProps> = ({ style, onLayout }) => {
  return (
    <CameraViewNative 
      style={[styles.camera, style]}
      onLayout={onLayout}
    />
  );
};

const styles = StyleSheet.create({
  camera: {
    flex: 1,
    backgroundColor: 'black',
  },
});

export default CameraView;
