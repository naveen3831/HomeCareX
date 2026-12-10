import React from 'react';
import AppRoutes from './routes/AppRoutes';
import PushNotificationManager from './components/common/PushNotificationManager';

export const App: React.FC = () => {
  return (
    <>
      <PushNotificationManager />
      <AppRoutes />
    </>
  );
};

export default App;