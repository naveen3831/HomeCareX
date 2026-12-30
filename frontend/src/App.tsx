import React from 'react';
import AppRoutes from './routes/AppRoutes';
import PushNotificationManager from './components/common/PushNotificationManager';
import MaxLengthToastObserver from './components/common/MaxLengthToastObserver';
import RealtimeDashboardSync from './components/common/RealtimeDashboardSync';

export const App: React.FC = () => {
  return (
    <>
      <PushNotificationManager />
      <MaxLengthToastObserver />
      <RealtimeDashboardSync />
      <AppRoutes />
    </>
  );
};

export default App;