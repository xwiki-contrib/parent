#!/bin/bash

# ---------------------------------------------------------------------------
# See the NOTICE file distributed with this work for additional
# information regarding copyright ownership.
#
# This is free software; you can redistribute it and/or modify it
# under the terms of the GNU Lesser General Public License as
# published by the Free Software Foundation; either version 2.1 of
# the License, or (at your option) any later version.
#
# This software is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the GNU
# Lesser General Public License for more details.
#
# You should have received a copy of the GNU Lesser General Public
# License along with this software; if not, write to the Free
# Software Foundation, Inc., 51 Franklin St, Fifth Floor, Boston, MA
# 02110-1301 USA, or see the FSF site: http://www.fsf.org.
# ---------------------------------------------------------------------------

# Make sure we're up to date with what's on the server
git pull --rebase || exit 1

# Make sure the release commit and tag can be pushed before changing anything locally, so that a user without write
# access does not end up with a release commit and tag to clean up. A dry run push still asks the server for write
# access, without sending anything.
currentBranch=$(git symbolic-ref --short HEAD) || exit 1
if ! git push --dry-run origin "HEAD:${currentBranch}"; then
  echo -e "\033[0;31mYou are not allowed to push to the ${currentBranch} branch of $(git remote get-url origin), stopping before releasing anything.\033[0m"
  exit 1
fi

# Collect the modules.
modules=()
currentFolderName=${PWD##*/}
for module in *; do
  # Skip files and symbolic links.
  # Use only the folders that starts with '<currentFolderName>-'
  if [[ -d $module && ! -L $module && $module == $currentFolderName-* ]]; then
    modules+=("$module")
  fi
done

function callForEachModule() {
  for module in "${modules[@]}"; do
    $1 "${module}"
  done
}

function set_version() {
  cd $1

  echo -e "\033[0;32m* Set version ${VERSION} in ${1}\033[0m"
  mvn versions:set -DgenerateBackupPoms=false -DnewVersion=$VERSION

  cd ..
}

function set_version_all() {
  echo              "*****************************"
  echo -e "\033[0;32m    Set version ${VERSION} in all pom files\033[0m"
  echo              "*****************************"

  callForEachModule set_version

  update_documentation
}

function set_parent_version() {
  cd $1

  echo -e "\033[0;32m* Set parent version ${PARENT_VERSION} in ${1}\033[0m"
  mvn versions:update-parent -DskipResolution=true -DgenerateBackupPoms=false -DparentVersion=$PARENT_VERSION

  cd ..
}

function set_parent_version_all() {
  echo              "*****************************"
  echo -e "\033[0;32m    Set parent version ${PARENT_VERSION} in all pom files\033[0m"
  echo              "*****************************"

  callForEachModule set_parent_version
}

function commit_all() {
  echo              "*****************************"
  echo -e "\033[0;32m    Commit new version\033[0m"
  echo              "*****************************"

  git commit -a -m "[release] Set version" || true
}

function tag_all() {
  echo              "*****************************"
  echo -e "\033[0;32m    Create tag for new version\033[0m"
  echo              "*****************************"

  git tag -m "Tagging ${currentFolderName}-${VERSION}" ${currentFolderName}-${VERSION}
}

function push_all() {
  echo              "*****************************"
  echo -e "\033[0;32m    Push changes and tag\033[0m"
  echo              "*****************************"

  git push origin "HEAD:${currentBranch}" "refs/tags/${currentFolderName}-${VERSION}"
}

function deploy_pom() {
  cd $1

  echo -e "\033[0;32m* Deploy ${1} ${VERSION}\033[0m"
  if command -v xmvn &> /dev/null; then
    xmvn clean deploy -DperformRelease=true -Prelease,release-parent
  else
    mvn clean deploy -DperformRelease=true -Prelease,release-parent
  fi

  cd ..
}

function deploy_all() {
  echo              "*****************************"
  echo -e "\033[0;32m    Deploy all pom files\033[0m"
  echo              "*****************************"

  callForEachModule deploy_pom
}

function update_documentation() {
  echo              "*****************************"
  echo -e "\033[0;32m    Update documentation\033[0m"
  echo              "*****************************"

  sed -i -e "s/$PREVIOUS_VERSION/$VERSION/g" README.md
}

# Check version to release
if [[ -z $VERSION ]]
then
  cd "${modules[0]}"
  current_version=$(mvn -q -Dexec.executable="echo" -Dexec.args='${project.version}' --non-recursive exec:exec)
  cd ..
  n=${current_version##*[!0-9]}
  p=${current_version%%$n}
  next_version=$p$((n+1))

  echo -e "Which version of the Contrib Parent are you releasing?"
  read -e -p "> ($next_version) " tmp
  if [[ $tmp ]]
  then
    next_version=$tmp
  fi

  export PREVIOUS_VERSION=$current_version
  export VERSION=$next_version

  echo -n -e "\033[0m"
fi

# Check parent version to update
if [[ -z $PARENT_VERSION ]]
then
  cd "${modules[0]}"
  parent_version=$(mvn -q -Dexec.executable="echo" -Dexec.args='${project.parent.version}' --non-recursive exec:exec)
  cd ..

  echo -e "Which version of XWiki should be used?"
  read -e -p "> ($parent_version) " tmp
  if [[ $tmp ]]
  then
    export PARENT_VERSION=$tmp
  fi

  echo -n -e "\033[0m"
fi

set -e

set_version_all
if [[ ! -z $PARENT_VERSION ]]; then
  set_parent_version_all
fi
commit_all
tag_all
# Push before deploying: a pushed tag can still be deleted if the deploy fails, while deployed poms cannot be taken
# back from the Maven repository if the push fails.
push_all
deploy_all
