enum AppChannel { ru, gp }

const appChannelName = String.fromEnvironment(
  'APP_CHANNEL',
  defaultValue: 'ru',
);

// Unknown channel values must never enable the Russia payment flow.
const appChannel = appChannelName == 'ru' ? AppChannel.ru : AppChannel.gp;
const isRussiaChannel = appChannel == AppChannel.ru;
