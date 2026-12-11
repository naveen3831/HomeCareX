import React from 'react';
import AppRoutes from './routes/AppRoutes';
import PushNotificationManager from './components/common/PushNotificationManager';
import MaxLengthToastObserver from './components/common/MaxLengthToastObserver';

export const App: React.FC = () => {
  return (
    <>
      <PushNotificationManager />
      <MaxLengthToastObserver />
      <AppRoutes />
    </>
  );
};

export default App;