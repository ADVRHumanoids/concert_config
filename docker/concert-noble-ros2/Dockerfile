FROM hhcmhub/xbot2-noble-robot:v1.0.19


# concert specific packages
RUN cd xbot2_ws && \
    sudo chown user src && \
    cd recipes/multidof_recipes && git pull origin ros2 && \
    forest grow iit-concert-ros-pkg xbot2_diagnostics

# source mounted concert_config
RUN echo 'source ~/xbot2_ws/src/concert_config/$CONFIG_PATH_DOCKER' >> ~/.bashrc

# realsense and Intel VAAPI runtime (needed by rtsp_image_transport's H.264 VAAPI encoder)
RUN sudo apt update && sudo apt install -y \
    ros-$ROS_DISTRO-realsense2-camera \
    ros-$ROS_DISTRO-rtsp-image-transport \
    gstreamer1.0-rtsp \
    intel-media-va-driver-non-free \
    vainfo

RUN cd /home/user/xbot2_ws/src/network_bridge && ./scripts/install_mediamtx.sh

ARG CUDA_VERSION=
RUN if [ -n "$CUDA_VERSION" ]; then \
        wget -q -O /tmp/cuda-keyring.deb \
            https://developer.download.nvidia.com/compute/cuda/repos/ubuntu2404/x86_64/cuda-keyring_1.1-1_all.deb && \
        sudo dpkg -i /tmp/cuda-keyring.deb && rm /tmp/cuda-keyring.deb && \
        sudo apt-get update && \
        sudo apt-get install -y --no-install-recommends cuda-nvcc-$CUDA_VERSION cuda-cudart-dev-$CUDA_VERSION; \
    fi
