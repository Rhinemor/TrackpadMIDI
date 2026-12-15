void *steamConnect(int *status);
int steamSend(void *device, int channel, int frequency, int gain);
void steamDisconnect(void *device);
