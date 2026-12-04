"""Concert's three topic bridges, one end each: localization and navigation over UDP (rviz), goals
over TCP (host to robot). side:=robot on the control PC (data/control/*_bridge_robot.yaml),
side:=host on the pilot PC (data/pilot/*_bridge_host.yaml, with the robot's address).

  ros2 launch <concert_config>/launch/topic_bridges.launch.py side:=host
"""

import os

from launch import LaunchDescription
from launch.actions import DeclareLaunchArgument, OpaqueFunction
from launch.substitutions import LaunchConfiguration
from launch_ros.actions import Node

DATA_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "data")
BRIDGES = ("localization", "nav", "goal")


def _bridges(context):
    side = LaunchConfiguration("side").perform(context)
    if side not in ("robot", "host"):
        raise ValueError(f"side must be robot or host, got '{side}'")
    config_dir = os.path.join(DATA_DIR, "control" if side == "robot" else "pilot")
    return [
        Node(
            package="network_bridge",
            executable="topic_bridge",
            name=f"{name}_bridge",
            output="screen",
            parameters=[os.path.join(config_dir, f"{name}_bridge_{side}.yaml")],
        )
        for name in BRIDGES
    ]


def generate_launch_description():
    return LaunchDescription(
        [
            DeclareLaunchArgument("side", description="robot or host"),
            OpaqueFunction(function=_bridges),
        ]
    )
